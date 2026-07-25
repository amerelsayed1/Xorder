<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('plans', function (Blueprint $table) {
            // Presentation fields so the plans catalog can drive the public
            // landing pricing directly (single source of truth). `name` stays the
            // canonical English name + the string restaurants are assigned by;
            // `name_ar` is the Arabic display name shown on the site.
            $table->string('name_ar', 100)->nullable()->after('name');
            $table->string('subtitle_en', 255)->nullable()->after('name_ar');
            $table->string('subtitle_ar', 255)->nullable()->after('subtitle_en');
            // Yearly price. Null means "same as monthly not offered" — the card
            // falls back to the monthly amount when a yearly price is not set.
            $table->decimal('price_yearly', 10, 2)->nullable()->after('price');
            // Highlights one plan with the "Recommended" badge on the landing.
            $table->boolean('is_recommended')->default(false)->after('is_active');
        });
    }

    public function down(): void
    {
        Schema::table('plans', function (Blueprint $table) {
            $table->dropColumn(['name_ar', 'subtitle_en', 'subtitle_ar', 'price_yearly', 'is_recommended']);
        });
    }
};
