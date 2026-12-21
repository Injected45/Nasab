<?php

namespace App\Services;

use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;

/**
 * One-time sign-in codes sent by WhatsApp, as in the Rehala agent app: six
 * digits, kept hashed; three wrong ones stop the account for 5, then 15, then
 * 30 minutes; at most five codes in ten minutes.
 */
class LoginCodes
{
    public const DIGITS = 6;

    /** Seconds a code stays good. */
    public const TTL = 120;

    private const LOCK_STEPS = [300, 900, 1800];

    public function __construct(private readonly WhatsApp $whatsapp) {}

    /** Stores a new code for $user (the older ones end) and returns it. */
    public function create(User $user, int $ttl = self::TTL): string
    {
        $code = (string) random_int(10 ** (self::DIGITS - 1), 10 ** self::DIGITS - 1);
        DB::transaction(function () use ($user, $code, $ttl) {
            User::query()->whereKey($user->id)->lockForUpdate()->first();
            DB::table('login_codes')->where('created_at', '<', now()->subDay())->delete();
            $recent = DB::table('login_codes')->where('user_id', $user->id)->where('created_at', '>', now()->subMinutes(10))->count();
            abort_if($recent >= 5, 429, 'محاولات كثيرة. أعد المحاولة بعد عشر دقائق.');
            DB::table('login_codes')->where('user_id', $user->id)->whereNull('used_at')->where('expires_at', '>', now())->update(['expires_at' => now()]);
            DB::table('login_codes')->insert([
                'user_id' => $user->id,
                'code_hash' => Hash::make($code),
                'expires_at' => now()->addSeconds($ttl),
                'created_at' => now(),
            ]);
        });

        return $code;
    }

    public function send(User $user): void
    {
        $this->refuseLocked($user);
        $code = $this->create($user);
        try {
            $this->whatsapp->send($user->phone, "رمز الدخول إلى تطبيق نسب برعاص: $code\nلا تعطِ هذا الرمز لأحد.");
        } catch (HttpExceptionInterface $e) {
            // A code that never arrived does not count against the limit.
            DB::table('login_codes')->where('user_id', $user->id)->orderByDesc('id')->limit(1)->delete();
            throw $e;
        }
    }

    public function refuseLocked(User $user): void
    {
        $left = Cache::get("login-lock:$user->id", 0) - now()->getTimestamp();
        abort_if($left > 0, 429, self::lockMessage($left));
    }

    /**
     * Checks $code inside the caller's transaction (which holds the user row).
     * Returns null when it is right, else [status, message].
     */
    public function check(User $user, string $code): ?array
    {
        $pending = DB::table('login_codes')->where('user_id', $user->id)->whereNull('used_at')->where('expires_at', '>', now())->get();
        if ($pending->isEmpty()) {
            return [422, 'انتهت صلاحية الرمز. اطلب رمزاً جديداً.'];
        }
        $right = $pending->first(fn ($c) => Hash::check($code, $c->code_hash));
        if ($right === null) {
            return $this->strike($user);
        }
        DB::table('login_codes')->where('id', $right->id)->update(['used_at' => now()]);
        foreach (['lock', 'fails', 'strikes'] as $key) {
            Cache::forget("login-$key:$user->id");
        }

        return null;
    }

    /** Lets the account in again, for a code printed on the server. */
    public function unlock(User $user): void
    {
        foreach (['lock', 'fails', 'strikes'] as $key) {
            Cache::forget("login-$key:$user->id");
        }
    }

    private function strike(User $user): array
    {
        $left = 2 - Cache::get("login-fails:$user->id", 0);
        if ($left > 0) {
            Cache::put("login-fails:$user->id", 3 - $left, 86400);

            return [422, 'رمز التحقق غير صحيح. '.($left === 1 ? 'بقيت لك محاولة واحدة.' : 'بقيت لك محاولتان.')];
        }
        $strikes = Cache::get("login-strikes:$user->id", 0) + 1;
        $seconds = self::LOCK_STEPS[min($strikes, 3) - 1];
        Cache::put("login-strikes:$user->id", $strikes, 86400);
        Cache::put("login-lock:$user->id", now()->getTimestamp() + $seconds, $seconds);
        Cache::forget("login-fails:$user->id");
        DB::table('login_codes')->where('user_id', $user->id)->whereNull('used_at')->update(['expires_at' => now()]);

        return [429, self::lockMessage($seconds)];
    }

    private static function lockMessage(int $seconds): string
    {
        $minutes = (int) ceil($seconds / 60);

        return "تم إيقاف المحاولات مؤقتاً بعد 3 محاولات خاطئة. حاول بعد $minutes ".($minutes >= 3 && $minutes <= 10 ? 'دقائق.' : 'دقيقة.');
    }
}
