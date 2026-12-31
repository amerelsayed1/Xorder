<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * tax-change-safety stage 4: the money revision a till last reported in its
 * heartbeat (its open shift's, else its live one). Null for a till that has
 * not reported one, i.e. a build from before this feature. Telemetry, last
 * write wins, like the other heartbeat columns. Nullable, no default: instant.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('pos_terminals', function (Blueprint $table) {
            $table->unsignedInteger('money_revision')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('pos_terminals', function (Blueprint $table) {
            $table->dropColumn('money_revision');
        });
    }
};
