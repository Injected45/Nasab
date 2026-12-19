<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * What is written about a wife from outside the family who has no record of
 * her own (owner, 2026-12-19): her four-part name, her tribe and the like.
 * Once she has a record, it is that record's `bio`.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('marriages', function (Blueprint $table) {
            $table->text('wife_info')->nullable()->after('wife_name');
        });
    }

    public function down(): void
    {
        Schema::table('marriages', function (Blueprint $table) {
            $table->dropColumn('wife_info');
        });
    }
};
