<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Per-item prices for the sizes of a shared ("library") size group.
 *
 * A library size group carries one price per size; an item that links it can
 * set its own price, its own sale price, or stop selling a size, without
 * leaving the library (names, order and new sizes still flow through). A row
 * exists only where the owner changed something; no row means the library
 * price stands. Additive: a new table, no backfill, no lock on existing tables.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('menu_item_option_prices', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->foreignId('menu_item_id')->constrained()->cascadeOnDelete();
            $table->foreignId('option_id')->constrained()->cascadeOnDelete();
            // Null = the library price stands for this item.
            $table->decimal('price', 10, 2)->nullable();
            $table->decimal('discounted_price', 10, 2)->nullable();
            $table->boolean('is_offered')->default(true);
            $table->timestamps();

            $table->unique(['menu_item_id', 'option_id']);
            $table->index('option_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('menu_item_option_prices');
    }
};
