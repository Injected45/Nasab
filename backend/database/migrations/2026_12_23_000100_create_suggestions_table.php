<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/*
 * «مقترحاتي» (owner, 2026-12-23): a subscriber writes a title (30 letters at
 * most) and a suggestion (400 at most) to the administration, which reads it
 * in «مقترحات الأعضاء», marks it and may answer in writing.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('suggestions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('title', 100);
            $table->text('body');
            // new, read (the administration opened it), done (followed up).
            $table->string('status', 10)->default('new')->index();
            $table->text('reply')->nullable();
            $table->timestamp('replied_at')->nullable();
            $table->timestamp('read_at')->nullable();
            $table->timestamp('done_at')->nullable();
            $table->timestamps();
            $table->index(['user_id', 'id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('suggestions');
    }
};
