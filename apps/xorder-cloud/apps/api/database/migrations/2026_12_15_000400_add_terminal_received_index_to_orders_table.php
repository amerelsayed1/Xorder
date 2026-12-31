<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Guest paging per till: "this till's orders received in the last few minutes".
 * `pos_terminal_id` has no index on PostgreSQL (foreignId()->constrained() makes
 * none there). Building it locks writes to `orders` while it runs: deploy at a
 * quiet hour.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->index(['pos_terminal_id', 'received_at'], 'orders_pos_terminal_received_idx');
        });
    }

    public function down(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->dropIndex('orders_pos_terminal_received_idx');
        });
    }
};
