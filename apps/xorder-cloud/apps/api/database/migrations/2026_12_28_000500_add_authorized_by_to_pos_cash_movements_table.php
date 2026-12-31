<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * POS-BE-039: the supervisor who approved a cash movement on the till, as
 * `pos_refunds.authorized_by_user_id` already is for a refund. Null when nobody
 * was asked; no backfill. On PostgreSQL this briefly blocks reads and writes of
 * `pos_cash_movements`, and writes to `users`, while the foreign key is added.
 * Run it before the new code serves traffic: every cash movement writes the column.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('pos_cash_movements', function (Blueprint $table) {
            $table->foreignId('authorized_by_user_id')->nullable()->constrained('users')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('pos_cash_movements', function (Blueprint $table) {
            $table->dropConstrainedForeignId('authorized_by_user_id');
        });
    }
};
