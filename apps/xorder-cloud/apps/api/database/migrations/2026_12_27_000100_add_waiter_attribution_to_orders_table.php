<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * dashboard-pos-orders: who sent a waiter order, and in which waiter shift.
 * `acting_user_id` cannot carry it: settling at the till overwrites it with
 * the cashier. Set once on the first round, never changed after; no backfill.
 *
 * No foreign keys, following `pos_shift_id`: adding one makes PostgreSQL check
 * every existing order under a lock. Adding nullable columns without a default
 * is instant there, but the four index builds lock writes to `orders` while
 * they run: deploy at a quiet hour (same rule as 2026_12_15_000400).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->unsignedBigInteger('waiter_user_id')->nullable();
            $table->unsignedBigInteger('pos_waiter_shift_id')->nullable();

            $table->index(['restaurant_id', 'source', 'created_at'], 'orders_restaurant_source_created_idx');
            $table->index(['restaurant_id', 'pos_shift_id'], 'orders_restaurant_pos_shift_idx');
            $table->index(['restaurant_id', 'waiter_user_id'], 'orders_restaurant_waiter_idx');
            $table->index(['restaurant_id', 'pos_waiter_shift_id'], 'orders_restaurant_waiter_shift_idx');
        });
    }

    public function down(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->dropIndex('orders_restaurant_source_created_idx');
            $table->dropIndex('orders_restaurant_pos_shift_idx');
            $table->dropIndex('orders_restaurant_waiter_idx');
            $table->dropIndex('orders_restaurant_waiter_shift_idx');
        });
        Schema::table('orders', function (Blueprint $table) {
            $table->dropColumn(['waiter_user_id', 'pos_waiter_shift_id']);
        });
    }
};
