<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * What a popup card is made of: a menu item, or a name typed only for the
 * offer (menu_item_id null), which never becomes a menu item.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('menu_popup_card_lines', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->foreignId('menu_popup_card_id')->constrained()->cascadeOnDelete();
            $table->string('role', 10); // item | buy | get
            $table->foreignId('menu_item_id')->nullable()->constrained()->nullOnDelete();
            $table->string('name_ar', 150)->nullable();
            $table->string('name_en', 150)->nullable();
            $table->unsignedSmallInteger('quantity')->default(1);
            $table->unsignedInteger('sort_order')->default(0);
            $table->timestamps();

            // PostgreSQL does not index a foreign key by itself.
            $table->index('restaurant_id');
            $table->index('menu_popup_card_id');
            $table->index('menu_item_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('menu_popup_card_lines');
    }
};
