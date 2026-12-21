<?php

use App\Support\Phone;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Sign-in by phone and a code sent by WhatsApp (owner, 2026-12-21). An account
 * needs no password any more, and every phone is kept in one form so that the
 * number typed at sign-in finds it.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('password')->nullable()->change();
        });

        Schema::create('login_codes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('code_hash');
            $table->timestamp('expires_at');
            $table->timestamp('used_at')->nullable();
            $table->timestamp('created_at')->nullable();
            $table->index(['user_id', 'created_at']);
        });

        foreach (DB::table('users')->get(['id', 'phone']) as $u) {
            $phone = Phone::normalize($u->phone);
            if ($phone !== null && $phone !== $u->phone && ! DB::table('users')->where('phone', $phone)->exists()) {
                DB::table('users')->where('id', $u->id)->update(['phone' => $phone]);
            }
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('login_codes');
    }
};
