<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\Role;
use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Models\User;
use App\Services\AuditLogger;
use App\Services\LineageService;
use App\Services\UserActivity;
use App\Support\Phone;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/**
 * Accounts (super admin). A subscriber is registered by name and phone, and
 * signs in with that phone alone. Anyone but a super admin is a person of the
 * tree (linked_person_id), sees the whole tree or his own line up to a chosen
 * ancestor with his descendants (view_scope, view_root_person_id), and adds
 * in his own branch directly, through review, or not at all (role).
 */
class UserController extends Controller
{
    public function __construct(private readonly AuditLogger $audit, private readonly LineageService $lineage) {}

    public function index(Request $request): AnonymousResourceCollection
    {
        $this->authorizeAdmin($request);

        return UserResource::collection(User::query()->with(['branchRoot', 'viewRoot'])->orderBy('name')->paginate(100));
    }

    public function activity(Request $request, User $user, UserActivity $activity): JsonResponse
    {
        $this->authorizeAdmin($request);

        return response()->json($activity->for($user));
    }

    public function store(Request $request): JsonResponse
    {
        $this->authorizeAdmin($request);
        $data = $this->place($this->validated($request, null), null);

        // fresh(): load DB defaults (is_active) into the response.
        $user = User::query()->create($data)->fresh();
        $this->audit->log($request->user(), 'user.created', $user, after: $user->attributesToArray());

        return (new UserResource($user->load(['branchRoot', 'viewRoot'])))->response()->setStatusCode(201);
    }

    public function update(Request $request, User $user): UserResource
    {
        $this->authorizeAdmin($request);
        $data = $this->validated($request, $user);
        $role = isset($data['role']) ? Role::from($data['role']) : $user->role;

        DB::transaction(function () use ($request, $user, $data, $role) {
            $losesAdmin = $user->isSuperAdmin() && $user->is_active
                && ($role !== Role::SuperAdmin || ($data['is_active'] ?? true) === false);
            if ($losesAdmin && ! User::query()
                ->where('role', Role::SuperAdmin)->where('is_active', true)
                ->whereKeyNot($user->id)->lockForUpdate()->exists()) {
                throw ValidationException::withMessages(['role' => 'لا يمكن إزالة آخر مدير أعلى نشط.']);
            }
            // A change of what the account is (role, person, view) is checked as a whole.
            if (array_intersect_key($data, array_flip(['role', 'linked_person_id', 'view_scope', 'view_root_person_id'])) !== []) {
                $data = $this->place($data, $user);
            }

            $before = $user->attributesToArray();
            $user->fill($data);
            // What this account may see or change is different: end its
            // sessions so devices reload the tree under the new scope.
            $scopeChanged = $user->isDirty(['role', 'branch_root_person_id', 'linked_person_id', 'view_scope', 'view_root_person_id']);
            $user->save();
            if ($user->is_active === false || $scopeChanged) {
                $user->tokens()->delete();
            }
            $this->audit->log($request->user(), 'user.updated', $user, before: $before, after: $user->attributesToArray());
        });

        return new UserResource($user->fresh()->load(['branchRoot', 'viewRoot']));
    }

    private function validated(Request $request, ?User $user): array
    {
        $sometimes = $user ? ['sometimes'] : [];
        $personExists = Rule::exists('persons', 'id')->whereNull('deleted_at');
        // One form for every number, so the one typed at sign-in finds it.
        if ($request->has('phone')) {
            $request->merge(['phone' => Phone::normalize((string) $request->input('phone')) ?? $request->input('phone')]);
        }

        return $request->validate([
            'name' => [...$sometimes, 'required', 'string', 'max:100'],
            'phone' => [...$sometimes, 'required', 'string', 'regex:/^\+[0-9]{8,15}$/', Rule::unique('users', 'phone')->ignore($user?->id)],
            'role' => [...$sometimes, 'required', Rule::enum(Role::class)],
            'linked_person_id' => ['nullable', 'integer', $personExists],
            'view_scope' => ['sometimes', Rule::in(['all', 'line'])],
            'view_root_person_id' => ['nullable', 'integer', $personExists],
            'is_active' => ['sometimes', 'boolean'],
        ], [
            'phone.regex' => 'رقم الهاتف غير صالح.',
            'phone.unique' => 'رقم الهاتف مستخدم لحساب آخر.',
        ]);
    }

    /**
     * The whole account after this change, checked as one: a person of the
     * tree for anyone but a super admin, a ceiling that is one of his own
     * ancestors, and the branch he adds in is his own.
     */
    private function place(array $data, ?User $user): array
    {
        $pick = fn (string $field, mixed $now) => array_key_exists($field, $data) ? $data[$field] : $now;
        $role = Role::from($pick('role', $user?->role->value));
        $linked = $pick('linked_person_id', $user?->linked_person_id);
        $scope = $pick('view_scope', $user?->view_scope ?? 'all');
        $ceiling = $pick('view_root_person_id', $user?->view_root_person_id);

        if ($role === Role::SuperAdmin) {
            return [...$data, 'role' => $role->value, 'view_scope' => 'all', 'view_root_person_id' => null, 'branch_root_person_id' => null];
        }
        if ($linked === null) {
            throw ValidationException::withMessages(['linked_person_id' => 'اختر اسم المشترك من الشجرة.']);
        }
        if ($scope === 'line') {
            if ($ceiling === null) {
                throw ValidationException::withMessages(['view_root_person_id' => 'اختر الجد الذي يرى نسبه حتى يبلغه.']);
            }
            if (! $this->lineage->isUnder($linked, $ceiling)) {
                throw ValidationException::withMessages(['view_root_person_id' => 'هذا الاسم ليس من أجداده.']);
            }
        } else {
            $ceiling = null;
        }

        return [
            ...$data,
            'role' => $role->value,
            'linked_person_id' => $linked,
            'view_scope' => $scope,
            'view_root_person_id' => $ceiling,
            // He adds in his own branch: him and his descendants.
            'branch_root_person_id' => $role === Role::Viewer ? null : $linked,
        ];
    }

    private function authorizeAdmin(Request $request): void
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'إدارة المستخدمين متاحة للإدارة العليا فقط.');
        }
    }
}
