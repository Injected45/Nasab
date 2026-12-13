<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** When each account last used the app, not only when it last typed its password. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('last_seen_at')->nullable()->after('last_login_at');
        });

        // Existing accounts: the newest use of any of their tokens, else the last sign-in.
        foreach (DB::table('users')->get(['id', 'last_login_at']) as $user) {
            $used = DB::table('personal_access_tokens')
                ->where('tokenable_type', 'App\\Models\\User')
                ->where('tokenable_id', $user->id)
                ->max('last_used_at');
            DB::table('users')->where('id', $user->id)->update(['last_seen_at' => $used ?? $user->last_login_at]);
        }
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn('last_seen_at');
        });
    }
};
