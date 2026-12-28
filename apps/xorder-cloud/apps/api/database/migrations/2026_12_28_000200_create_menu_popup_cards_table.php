<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Cards of the popup a diner sees when the menu opens (menu-offers-dialog):
 * a best seller, a deal or a combo. Display only: nothing here prices an order.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('menu_popup_cards', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->string('type', 20); // best_seller | deal | combo
            $table->string('title_ar', 150)->nullable();
            $table->string('title_en', 150)->nullable();
            $table->string('text_ar', 500)->nullable();
            $table->string('text_en', 500)->nullable();
            // What the "get" part of a deal costs, in words. Null = free.
            $table->string('benefit_ar', 120)->nullable();
            $table->string('benefit_en', 120)->nullable();
            $table->string('image_url', 2048)->nullable();
            $table->decimal('price', 10, 2)->nullable(); // combo only, shown not charged
            $table->boolean('is_active')->default(false);
            $table->timestamp('starts_at')->nullable();
            $table->timestamp('ends_at')->nullable();
            $table->unsignedInteger('sort_order')->default(0);
            $table->timestamps();

            $table->index(['restaurant_id', 'sort_order']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('menu_popup_cards');
    }
};
