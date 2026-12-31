<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * XORD-155: a diner's order sent twice is one order. `client_key` is the UUID
 * the menu makes for a basket and repeats until the server answers;
 * `client_payload_hash` is what was ordered under it, so the same key with a
 * changed basket is noticed. On the round, not the order: at a table each
 * basket is a round of one running bill.
 *
 * Both nullable, no default, no backfill (older rounds and older menus have
 * none; NULLs never collide). The unique index is built over all-null values,
 * which blocks writes to order_rounds for that short build on PostgreSQL.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('order_rounds', function (Blueprint $table) {
            $table->uuid('client_key')->nullable();
            $table->char('client_payload_hash', 64)->nullable();
            $table->unique(['restaurant_id', 'client_key']);
        });
    }

    public function down(): void
    {
        Schema::table('order_rounds', function (Blueprint $table) {
            $table->dropUnique(['restaurant_id', 'client_key']);
            $table->dropColumn(['client_key', 'client_payload_hash']);
        });
    }
};
