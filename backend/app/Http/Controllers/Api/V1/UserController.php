<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\Role;
use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Models\User;
use App\Services\AuditLogger;
use App\Services\LineageService;
use App\Services\TreeVersion;
use App\Services\UserActivity;
use App\Support\Phone;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/**
 * Accounts (super admin). A subscriber is registered by name and phone, and
 * signs in with that phone alone. Anyone but a super admin is a person of the
 * tree (linked_person_id), sees the whole tree or his own line up to a chosen
 * ancestor (view_scope, view_root_person_id) with the whole offspring of one
 * of that line: his own, his father's (his brothers), his grandfather's (his
 * uncles) and so on (view_branch_person_id), and adds in his own branch
 * directly, through review, or not at all (role).
 */
class UserController extends Controller
{
    public function __construct(
        private readonly AuditLogger $audit,
        private readonly LineageService $lineage,
        private readonly TreeVersion $versions,
    ) {}

    public function index(Request $request): AnonymousResourceCollection
    {
        $this->authorizeAdmin($request);

        return UserResource::collection(User::query()->whereNull('removed_at')->with(['branchRoot', 'viewRoot', 'viewBranch'])->orderBy('name')->paginate(100));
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

        return (new UserResource($user->load(['branchRoot', 'viewRoot', 'viewBranch'])))->response()->setStatusCode(201);
    }

    public function update(Request $request, User $user): UserResource
    {
        $this->authorizeAdmin($request);
        abort_if($user->removed_at !== null, 404);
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
            if (array_intersect_key($data, array_flip(['role', 'linked_person_id', 'view_scope', 'view_root_person_id', 'view_branch_person_id'])) !== []) {
                $data = $this->place($data, $user);
            }

            $before = $user->attributesToArray();
            $user->fill($data);
            // What this account may see or change, or how much of the app it
            // shows (simple_ui), is different. It stays signed in (owner,
            // 2026-12-22): its next delta answers 410, and the app reads /me
            // and the whole tree again, under the new role and part.
            if ($user->isDirty(['role', 'branch_root_person_id', 'linked_person_id', 'view_scope', 'view_root_person_id', 'view_branch_person_id', 'simple_ui'])) {
                $user->tree_reset_version = $this->versions->bump();
            }
            $user->save();
            if ($user->is_active === false) {
                $user->tokens()->delete();
            }
            $this->audit->log($request->user(), 'user.updated', $user, before: $before, after: $user->attributesToArray());
        });

        return new UserResource($user->fresh()->load(['branchRoot', 'viewRoot', 'viewBranch']));
    }

    /**
     * Deletes an account (owner, 2026-12-23): it is stopped and signed out on
     * every device, so the app closes for him and opens again only if he is
     * registered anew; its phone is freed for that. Nothing of the tree moves.
     * The row stays (removed_at), so that its name stays on what it wrote.
     */
    public function destroy(Request $request, User $user): Response
    {
        $this->authorizeAdmin($request);
        abort_if($user->removed_at !== null, 404);
        if ($user->id === $request->user()->id) {
            throw ValidationException::withMessages(['user' => 'لا يمكنك حذف حسابك.']);
        }

        DB::transaction(function () use ($request, $user) {
            $before = $user->attributesToArray();
            $user->tokens()->delete();
            DB::table('login_codes')->where('user_id', $user->id)->delete();
            $user->forceFill(['is_active' => false, 'removed_at' => now(), 'phone' => null])->save();
            $this->audit->log($request->user(), 'user.deleted', $user, before: $before, after: $user->attributesToArray());
        });

        return response()->noContent();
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
            'view_branch_person_id' => ['nullable', 'integer', $personExists],
            'is_active' => ['sometimes', 'boolean'],
            'simple_ui' => ['sometimes', 'boolean'],
        ], [
            'phone.regex' => 'رقم الهاتف غير صالح.',
            'phone.unique' => 'رقم الهاتف مستخدم لحساب آخر.',
        ]);
    }

    /**
     * The whole account after this change, checked as one: a person of the
     * tree for anyone but a super admin, a ceiling that is one of his own
     * ancestors, a branch he sees whole that is one of his line up to that
     * ceiling, and the branch he adds in is his own.
     */
    private function place(array $data, ?User $user): array
    {
        $pick = fn (string $field, mixed $now) => array_key_exists($field, $data) ? $data[$field] : $now;
        $role = Role::from($pick('role', $user?->role->value));
        $linked = $pick('linked_person_id', $user?->linked_person_id);
        $scope = $pick('view_scope', $user?->view_scope ?? 'all');
        $ceiling = $pick('view_root_person_id', $user?->view_root_person_id);
        $wide = $pick('view_branch_person_id', $user?->view_branch_person_id);

        if ($role === Role::SuperAdmin) {
            return [...$data, 'role' => $role->value, 'view_scope' => 'all', 'view_root_person_id' => null, 'view_branch_person_id' => null, 'branch_root_person_id' => null];
        }
        if ($linked === null) {
            throw ValidationException::withMessages(['linked_person_id' => 'اختر اسم المشترك من الشجرة.']);
        }
        if ($scope === 'line') {
            if ($ceiling === null) {
                throw ValidationException::withMessages(['view_root_person_id' => 'اختر الجد الذي يرى نسبه حتى يبلغه.']);
            }
            $up = $this->lineage->ancestorIds($linked);
            $at = array_search($ceiling, $up, true);
            if ($at === false) {
                throw ValidationException::withMessages(['view_root_person_id' => 'هذا الاسم ليس من أجداده.']);
            }
            // The branch he sees whole: one of his line, from him up to the
            // ceiling. His own is kept as null. One that no longer fits (his
            // person or ceiling changed, by an app that does not send it) goes
            // back to his own: narrowed, never widened.
            if ($wide === $linked) {
                $wide = null;
            }
            if ($wide !== null && ! in_array($wide, array_slice($up, 0, $at + 1), true)) {
                if (array_key_exists('view_branch_person_id', $data)) {
                    throw ValidationException::withMessages(['view_branch_person_id' => in_array($wide, $up, true)
                        ? 'الفروع التي يراها لا تعلو الجد الذي يرى نسبه حتى يبلغه.'
                        : 'هذا الاسم ليس من أجداده.']);
                }
                $wide = null;
            }
        } else {
            $ceiling = null;
            $wide = null;
        }

        return [
            ...$data,
            'role' => $role->value,
            'linked_person_id' => $linked,
            'view_scope' => $scope,
            'view_root_person_id' => $ceiling,
            'view_branch_person_id' => $wide,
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
