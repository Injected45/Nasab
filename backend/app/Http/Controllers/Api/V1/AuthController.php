<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\MeResource;
use App\Models\User;
use App\Services\LoginCodes;
use App\Support\Phone;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;

/**
 * Sign-in by phone and a code sent by WhatsApp from the company number
 * (owner, 2026-12-21). Only a phone the super admin registered gets a code.
 */
class AuthController extends Controller
{
    private const MAX_ATTEMPTS = 5;

    public function __construct(private readonly LoginCodes $codes) {}

    /** POST /auth/code: sends a code to the registered phone. */
    public function code(Request $request): JsonResponse
    {
        $user = $this->account($request);
        $this->codes->send($user);

        return response()->json([
            'masked_phone' => Phone::mask($user->phone),
            'expires_in' => LoginCodes::TTL,
            'digits' => LoginCodes::DIGITS,
        ]);
    }

    /** POST /auth/verify: the code opens a session on this device. */
    public function verify(Request $request): JsonResponse
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'digits:'.LoginCodes::DIGITS],
            'device_name' => ['required', 'string', 'max:100'],
        ], [
            'code.required' => 'يرجى إدخال رمز التحقق.',
            'code.digits' => 'رمز التحقق من '.LoginCodes::DIGITS.' أرقام.',
        ]);
        $user = $this->account($request);

        // The wrong guesses counted inside are kept even when the answer is a refusal.
        $refused = DB::transaction(function () use ($user, $data) {
            User::query()->whereKey($user->id)->lockForUpdate()->first();
            // Guesses sent together wait for the row lock: a lock set by the previous one holds.
            $this->codes->refuseLocked($user);

            return $this->codes->check($user, $data['code']);
        });
        if ($refused !== null) {
            return response()->json(['message' => $refused[1], 'errors' => ['code' => [$refused[1]]]], $refused[0]);
        }

        return $this->open($user, $data['device_name']);
    }

    /** Sign-in by password, where config('nasab.password_login') allows it. */
    public function login(Request $request): JsonResponse
    {
        abort_unless(config('nasab.password_login'), 403, 'الدخول برقم الهاتف ورمز يصلك على واتساب.');
        $data = $request->validate([
            'phone' => ['required', 'string', 'max:30'],
            'password' => ['required', 'string'],
            'device_name' => ['required', 'string', 'max:100'],
        ]);
        $phone = Phone::normalize($data['phone']) ?? $data['phone'];

        $key = 'login|'.$phone.'|'.$request->ip();
        if (RateLimiter::tooManyAttempts($key, self::MAX_ATTEMPTS)) {
            return response()->json(['message' => 'محاولات كثيرة، حاول لاحقاً.'], 429);
        }

        $user = User::query()->where('phone', $phone)->first();
        if ($user === null || $user->password === null || ! Hash::check($data['password'], $user->password)) {
            RateLimiter::hit($key, 60);

            return response()->json([
                'message' => 'بيانات الدخول غير صحيحة.',
                'errors' => ['phone' => ['بيانات الدخول غير صحيحة.']],
            ], 422);
        }
        if (! $user->is_active) {
            return response()->json(['message' => 'الحساب موقوف.'], 403);
        }

        RateLimiter::clear($key);

        return $this->open($user, $data['device_name']);
    }

    public function logout(Request $request): Response
    {
        $request->user()->currentAccessToken()->delete();

        return response()->noContent();
    }

    /** The registered, active account of the phone in the request. */
    private function account(Request $request): User
    {
        $request->validate(['phone' => ['required', 'string', 'max:30']], ['phone.required' => 'يرجى إدخال رقم الهاتف.']);
        $phone = Phone::normalize((string) $request->input('phone'));
        if ($phone === null) {
            abort(response()->json(['message' => 'رقم الهاتف غير صالح.', 'errors' => ['phone' => ['رقم الهاتف غير صالح.']]], 422));
        }
        $user = User::query()->where('phone', $phone)->first();
        if ($user === null) {
            $why = 'هذا الرقم غير مسجل في التطبيق. تواصل مع إدارة التطبيق لتسجيلك.';
            abort(response()->json(['message' => $why, 'errors' => ['phone' => [$why]]], 422));
        }
        abort_unless($user->is_active, 403, 'الحساب موقوف.');

        return $user;
    }

    private function open(User $user, string $device): JsonResponse
    {
        $user->forceFill(['last_login_at' => now(), 'last_seen_at' => now()]);
        // The first sign-in activates the account: «إدارة المستخدمين» orders by it.
        $user->first_login_at ??= now();
        $user->save();

        return response()->json([
            'token' => $user->createToken($device)->plainTextToken,
            'user' => new MeResource($user->fresh()),
        ]);
    }
}
