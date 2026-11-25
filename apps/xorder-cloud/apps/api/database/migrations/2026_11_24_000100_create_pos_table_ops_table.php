<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * POS-BE-034 — idempotency log for till table ops. Additive only: one new
 * table. A till that queued ops while offline replays them with the same
 * client_op_id; the second arrival is answered `duplicate`, never applied twice.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('pos_table_ops', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->string('client_op_id', 36);
            $table->foreignId('table_id')->constrained('dining_tables')->cascadeOnDelete();
            $table->timestamp('applied_at');

            $table->unique(['restaurant_id', 'client_op_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('pos_table_ops');
    }
};
