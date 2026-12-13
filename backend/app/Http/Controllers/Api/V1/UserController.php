<?php

namespace App\Http\Controllers\Api\V1;

use App\Enums\Role;
use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Models\User;
use App\Services\AuditLogger;
use App\Services\UserActivity;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

/** Account management (super_admin): replaces the app's role switcher. */
class UserController extends Controller
{
    public function __construct(private readonly AuditLogger $audit) {}

    public function index(Request $request): AnonymousResourceCollection
    {
        $this->authorizeAdmin($request);

        return UserResource::collection(User::query()->with('branchRoot')->orderBy('name')->paginate(100));
    }

    public function activity(Request $request, User $user, UserActivity $activity): JsonResponse
    {
        $this->authorizeAdmin($request);

        return response()->json($activity->for($user));
    }

    public function store(Request $request): JsonResponse
    {
        $this->authorizeAdmin($request);
        $data = $request->validate($this->rules(null), $this->messages());

        // fresh(): load DB defaults (is_active) into the response.
        $user = User::query()->create($data)->fresh();
        $this->audit->log($request->user(), 'user.created', $user, after: $user->attributesToArray());

        return (new UserResource($user->load('branchRoot')))->response()->setStatusCode(201);
    }

    public function update(Request $request, User $user): UserResource
    {
        $this->authorizeAdmin($request);
        $data = $request->validate($this->rules($user), $this->messages());
        $role = isset($data['role']) ? Role::from($data['role']) : $user->role;
        if ($role === Role::BranchSupervisor && ! array_key_exists('branch_root_person_id', $data) && $user->branch_root_person_id === null) {
            throw ValidationException::withMessages(['branch_root_person_id' => 'يجب تحديد الفرع للمشرف.']);
        }

        DB::transaction(function () use ($request, $user, $data, $role) {
            $losesAdmin = $user->isSuperAdmin() && $user->is_active
                && ($role !== Role::SuperAdmin || ($data['is_active'] ?? true) === false);
            if ($losesAdmin && ! User::query()
                ->where('role', Role::SuperAdmin)->where('is_active', true)
                ->whereKeyNot($user->id)->lockForUpdate()->exists()) {
                throw ValidationException::withMessages(['role' => 'لا يمكن إزالة آخر مدير أعلى نشط.']);
            }

            $before = $user->attributesToArray();
            $user->fill($data);
            // A new role or branch changes what this account may see: end its
            // sessions so devices reload the tree under the new privacy class.
            $scopeChanged = $user->isDirty(['role', 'branch_root_person_id']);
            $user->save();
            if ($user->is_active === false || $scopeChanged) {
                $user->tokens()->delete();
            }
            $this->audit->log($request->user(), 'user.updated', $user, before: $before, after: $user->attributesToArray());
        });

        return new UserResource($user->fresh()->load('branchRoot'));
    }

    private function rules(?User $user): array
    {
        $sometimes = $user ? ['sometimes'] : [];
        $personExists = Rule::exists('persons', 'id')->whereNull('deleted_at');

        return [
            'name' => [...$sometimes, 'required', 'string', 'max:100'],
            'phone' => [...$sometimes, 'required', 'string', 'regex:/^\+?[0-9]{8,15}$/', Rule::unique('users', 'phone')->ignore($user?->id)],
            'role' => [...$sometimes, 'required', Rule::enum(Role::class)],
            'branch_root_person_id' => ['nullable', 'integer', 'required_if:role,branch_supervisor', $personExists],
            'linked_person_id' => ['nullable', 'integer', $personExists],
            'password' => [...($user ? ['sometimes'] : ['required']), 'string', 'min:8'],
            'is_active' => ['sometimes', 'boolean'],
        ];
    }

    private function messages(): array
    {
        return [
            'branch_root_person_id.required_if' => 'يجب تحديد الفرع للمشرف.',
            'phone.regex' => 'رقم الهاتف غير صالح.',
        ];
    }

    private function authorizeAdmin(Request $request): void
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'إدارة المستخدمين متاحة للإدارة العليا فقط.');
        }
    }
}
