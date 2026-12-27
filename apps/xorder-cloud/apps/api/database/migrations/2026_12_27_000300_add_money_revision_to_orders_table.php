<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * tax-change-safety stage 3: which money revision a till sale was priced with
 * (pos_money_revisions.revision of the order's restaurant). Null on every
 * order stored before it, and on a sale from a till that sends none: those
 * were priced with the live rules. A nullable column with no default and no
 * index: instant on PostgreSQL, no rewrite, no backfill.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->unsignedInteger('money_revision')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->dropColumn('money_revision');
        });
    }
};
