<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Data-entry stage carried by the family source file (prophet_family.json:
 * 1 = the Prophet's lineage, 2 = the Ashraf line to «برعاص», 5 = local
 * families). Kept so imported data loses nothing.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('persons', function (Blueprint $table) {
            $table->unsignedTinyInteger('stage')->nullable()->after('bio');
        });
    }

    public function down(): void
    {
        Schema::table('persons', function (Blueprint $table) {
            $table->dropColumn('stage');
        });
    }
};
