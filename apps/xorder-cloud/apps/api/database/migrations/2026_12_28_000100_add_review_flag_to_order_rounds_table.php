<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * dine-in-order-review-flag: a QR round that may not have come from the
 * table is flagged "needs a check" (never refused). `review_reasons` is the
 * list of signal codes (off_site, off_network, new_customer, no_phone), null
 * when the round needs no check. The three `checked_*` columns record the
 * staff member who cleared it, and from which till (null from the waiter app).
 *
 * All nullable, no default, no index (read per order through the existing
 * unique (order_id, sequence)): instant on PostgreSQL, no rewrite, no backfill.
 * The two foreign keys validate against columns that are all null.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('order_rounds', function (Blueprint $table) {
            $table->json('review_reasons')->nullable();
            $table->timestamp('checked_at')->nullable();
            $table->foreignId('checked_by_user_id')->nullable()->constrained('users')->nullOnDelete();
            $table->foreignId('checked_by_terminal_id')->nullable()->constrained('pos_terminals')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('order_rounds', function (Blueprint $table) {
            $table->dropConstrainedForeignId('checked_by_terminal_id');
            $table->dropConstrainedForeignId('checked_by_user_id');
            $table->dropColumn(['review_reasons', 'checked_at']);
        });
    }
};
