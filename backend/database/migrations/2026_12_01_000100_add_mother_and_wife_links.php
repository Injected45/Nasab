<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Links carried by the family source file: a person's mother
 * (persons.mother_id, e.g. families traced through a daughter) and a
 * marriage's wife when she has her own record (marriages.wife_id).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('persons', function (Blueprint $table) {
            $table->foreignId('mother_id')->nullable()->after('father_id')->constrained('persons')->nullOnDelete();
        });
        Schema::table('marriages', function (Blueprint $table) {
            $table->foreignId('wife_id')->nullable()->after('husband_id')->constrained('persons')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('marriages', function (Blueprint $table) {
            $table->dropConstrainedForeignId('wife_id');
        });
        Schema::table('persons', function (Blueprint $table) {
            $table->dropConstrainedForeignId('mother_id');
        });
    }
};
