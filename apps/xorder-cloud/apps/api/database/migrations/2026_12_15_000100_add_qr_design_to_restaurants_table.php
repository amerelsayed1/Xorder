<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * QR code builder (docs/features/dynamic-qr, part A): the restaurant's one QR
 * design — colours, module and corner style, centre logo, frame and call to
 * action — applied to every QR the dashboard downloads or prints.
 *
 * Additive and nullable, no default: NULL means "never designed", which keeps
 * today's black-and-white images byte for byte. On PostgreSQL a nullable ADD
 * COLUMN without a default is a catalogue-only change (no table rewrite).
 * Guarded with hasColumn, as the neighbouring additive migrations are.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('restaurants', function (Blueprint $table) {
            if (! Schema::hasColumn('restaurants', 'qr_design')) {
                $table->json('qr_design')->nullable();
            }
        });
    }

    public function down(): void
    {
        Schema::table('restaurants', function (Blueprint $table) {
            $table->dropColumn('qr_design');
        });
    }
};
