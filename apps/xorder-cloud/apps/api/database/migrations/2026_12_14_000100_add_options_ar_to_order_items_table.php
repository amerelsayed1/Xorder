<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * XORD-131: Arabic option names frozen on the order line.
 *
 * `options` holds the picked options' names as one list of strings (English
 * first), read as such by every order resource and by the till. A platform
 * check sent from a waiter's handheld showed those English names to an Arabic
 * waiter, kitchen and receipt. This column freezes the Arabic names beside
 * them, index for index, at send — the same R1 rule that froze name_ar /
 * name_en — without changing what `options` holds.
 *
 * Additive and nullable: existing rows keep NULL and their readers fall back
 * to `options`. Guarded with hasColumn, as the R1 migration is.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('order_items', function (Blueprint $table) {
            if (! Schema::hasColumn('order_items', 'options_ar')) {
                $table->json('options_ar')->nullable()->after('options');
            }
        });
    }

    public function down(): void
    {
        Schema::table('order_items', function (Blueprint $table) {
            $table->dropColumn('options_ar');
        });
    }
};
