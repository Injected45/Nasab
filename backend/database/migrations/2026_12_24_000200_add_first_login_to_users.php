<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * When each account first entered the app (owner, 2026-12-24: «إدارة
 * المستخدمين» lists the activated accounts from the oldest activation down).
 * last_login_at is the last sign-in and moves with every one.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('first_login_at')->nullable()->after('last_login_at');
        });
        $this->fill();
    }

    /**
     * Accounts that signed in before: the oldest trace of them in the app (a
     * sign-in, a session, or something they wrote). Sign-in codes are kept a
     * day only, and a sign-out deletes its session, so take them all.
     */
    public function fill(): void
    {
        $min = fn (string $table, string $column, string $user, int $id) => DB::table($table)->where($user, $id)->min($column);
        foreach (DB::table('users')->get(['id', 'last_login_at']) as $u) {
            $times = array_filter([
                $u->last_login_at,
                DB::table('personal_access_tokens')->where('tokenable_type', 'App\\Models\\User')->where('tokenable_id', $u->id)->min('created_at'),
                $min('login_codes', 'used_at', 'user_id', $u->id),
                $min('audit_logs', 'created_at', 'user_id', $u->id),
                $min('change_requests', 'created_at', 'requested_by', $u->id),
                $min('chat_messages', 'created_at', 'author_user_id', $u->id),
                $min('suggestions', 'created_at', 'user_id', $u->id),
            ]);
            if ($times !== []) {
                DB::table('users')->where('id', $u->id)->update(['first_login_at' => min($times)]);
            }
        }
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('first_login_at');
        });
    }
};
