<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('persons', function (Blueprint $table) {
            $table->id();
            $table->string('first_name', 80);
            $table->string('first_name_normalized', 80)->default('')->index();
            $table->string('nickname', 120)->nullable();
            $table->string('nickname_normalized', 120)->nullable();
            $table->string('gender', 10)->default('male');
            $table->boolean('is_alive')->default(true);
            $table->foreignId('father_id')->nullable()->index()->constrained('persons')->nullOnDelete();
            $table->unsignedBigInteger('marriage_id')->nullable()->index();
            $table->smallInteger('birth_year')->nullable();
            $table->smallInteger('death_year')->nullable();
            $table->string('birth_place', 120)->nullable();
            $table->string('current_place', 120)->nullable();
            $table->string('burial_place', 120)->nullable();
            $table->string('verification', 20)->default('documented');
            $table->string('verification_source', 255)->nullable();
            $table->boolean('is_locked')->default(false);
            $table->text('bio')->nullable();
            $table->string('phone', 20)->nullable();
            $table->string('narration_path')->nullable();
            $table->string('narration_title', 150)->nullable();
            $table->unsignedSmallInteger('narration_duration_sec')->nullable();
            $table->unsignedInteger('version')->default(1);
            $table->unsignedBigInteger('tree_version')->default(0)->index();
            $table->foreignId('merged_into_id')->nullable()->constrained('persons')->nullOnDelete();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->foreignId('updated_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('marriages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('husband_id')->index()->constrained('persons')->cascadeOnDelete();
            $table->string('wife_name', 150);
            $table->string('origin_type', 10)->default('inside');
            $table->unsignedTinyInteger('order')->default(1);
            $table->unsignedInteger('version')->default(1);
            $table->unsignedBigInteger('tree_version')->default(0)->index();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::table('persons', function (Blueprint $table) {
            $table->foreign('marriage_id')->references('id')->on('marriages')->nullOnDelete();
        });

        Schema::table('users', function (Blueprint $table) {
            $table->foreignId('branch_root_person_id')->nullable()->after('role')->constrained('persons')->nullOnDelete();
            $table->foreignId('linked_person_id')->nullable()->after('branch_root_person_id')->constrained('persons')->nullOnDelete();
        });

        Schema::create('change_requests', function (Blueprint $table) {
            $table->id();
            $table->string('type', 10);
            $table->foreignId('person_id')->nullable()->constrained('persons')->nullOnDelete();
            $table->json('payload');
            $table->unsignedInteger('base_version')->nullable();
            $table->string('status', 10)->default('pending')->index();
            $table->foreignId('requested_by')->constrained('users')->cascadeOnDelete();
            $table->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('reviewed_at')->nullable();
            $table->string('review_note', 500)->nullable();
            $table->foreignId('resulting_person_id')->nullable()->constrained('persons')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('events', function (Blueprint $table) {
            $table->id();
            $table->string('type', 20);
            $table->string('title', 150);
            $table->text('details')->nullable();
            $table->date('event_date')->nullable();
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('settings', function (Blueprint $table) {
            $table->string('key', 64)->primary();
            $table->json('value');
        });

        Schema::create('audit_logs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->string('action', 40);
            $table->string('subject_type', 40);
            $table->unsignedBigInteger('subject_id')->nullable();
            $table->json('before')->nullable();
            $table->json('after')->nullable();
            $table->string('ip', 45)->nullable();
            $table->timestamp('created_at')->useCurrent();
            $table->index(['subject_type', 'subject_id']);
        });

        Schema::create('exports', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('format', 10);
            $table->string('status', 10)->default('queued');
            $table->string('path')->nullable();
            $table->boolean('include_sensitive')->default(false);
            $table->text('error')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('exports');
        Schema::dropIfExists('audit_logs');
        Schema::dropIfExists('settings');
        Schema::dropIfExists('events');
        Schema::dropIfExists('change_requests');
        Schema::table('users', function (Blueprint $table) {
            $table->dropConstrainedForeignId('linked_person_id');
            $table->dropConstrainedForeignId('branch_root_person_id');
        });
        Schema::table('persons', function (Blueprint $table) {
            $table->dropForeign(['marriage_id']);
        });
        Schema::dropIfExists('marriages');
        Schema::dropIfExists('persons');
    }
};
