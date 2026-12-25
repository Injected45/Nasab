<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * A picture in a message of المحادثات (owner, 2026-12-25: «امكانية لاظافة
 * ورفع صور وارسالها في المحادثات»). The file sits beside the recordings on the
 * narrations disk, with its light copies ([App\Support\Pictures]); its size as
 * it is seen (a phone photo turned upright) lets the app hold its place before
 * it has come.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('chat_messages', function (Blueprint $table) {
            $table->string('image_path')->nullable()->unique()->after('voice_ms');
            $table->unsignedSmallInteger('image_w')->nullable()->after('image_path');
            $table->unsignedSmallInteger('image_h')->nullable()->after('image_w');
        });
    }

    public function down(): void
    {
        Schema::table('chat_messages', function (Blueprint $table) {
            $table->dropUnique(['image_path']);
            $table->dropColumn(['image_path', 'image_w', 'image_h']);
        });
    }
};
