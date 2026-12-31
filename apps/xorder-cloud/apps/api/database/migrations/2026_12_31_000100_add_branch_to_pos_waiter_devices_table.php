<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * XORD-203: a waiter's phone may belong to one branch. `branch_scope` says
 * what an empty `branch_id` means: `all` (the whole restaurant, every phone
 * registered before this), `waiting` (new, nobody chose yet) or `branch`
 * whose branch was deleted, which must never read as "all".
 *
 * Additive: one nullable column, one with a constant default, no backfill.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('pos_waiter_devices', function (Blueprint $table) {
            $table->foreignId('branch_id')->nullable()->constrained()->nullOnDelete();
            $table->string('branch_scope', 10)->default('all');
        });
    }

    public function down(): void
    {
        Schema::table('pos_waiter_devices', function (Blueprint $table) {
            $table->dropConstrainedForeignId('branch_id');
            $table->dropColumn('branch_scope');
        });
    }
};
