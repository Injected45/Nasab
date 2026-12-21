<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * المحادثات: one table for the three rooms.
 *
 * - المجلس (hall): thread_user_id and peer_a both null; every account reads it.
 * - مراسلة الإدارة (board): thread_user_id is the subscriber; he and the super
 *   admins read it.
 * - محادثة خاصة (direct): peer_a < peer_b, the two subscribers; nobody else
 *   reads it, the super admin included.
 *
 * The room is never inferred on the client: the server says it (`Chat::roomOf`).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('chat_messages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('author_user_id')->nullable()->constrained('users')->nullOnDelete();
            // A snapshot taken when it was sent, not a join.
            $table->string('author_name', 150);
            $table->boolean('from_staff')->default(false);
            // At most 1000 characters (checked on sending); emptied when deleted.
            $table->text('body');
            $table->foreignId('thread_user_id')->nullable()->constrained('users')->cascadeOnDelete();
            // Sorted, peer_a < peer_b (checked on sending).
            $table->foreignId('peer_a')->nullable()->constrained('users')->cascadeOnDelete();
            $table->foreignId('peer_b')->nullable()->constrained('users')->cascadeOnDelete();
            $table->string('voice_path')->nullable()->unique();
            $table->unsignedInteger('voice_ms')->nullable();
            $table->timestamp('deleted_at')->nullable();
            $table->foreignId('deleted_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('created_at')->nullable();

            $table->index(['thread_user_id', 'id']);
            $table->index(['peer_a', 'peer_b', 'id']);
            $table->index(['author_user_id', 'created_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('chat_messages');
    }
};
