<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Opt-in geofence: when on, a table QR session must confirm the diner's
     * device is near the branch, or its orders are flagged for a staff check.
     * Off by default so existing restaurants are unaffected; the radius is a
     * platform-wide default (config('platform.table_presence_radius_m')).
     */
    public function up(): void
    {
        Schema::table('restaurants', function (Blueprint $table) {
            $table->boolean('require_table_presence')->default(false)->after('longitude');
        });
    }

    public function down(): void
    {
        Schema::table('restaurants', function (Blueprint $table) {
            $table->dropColumn('require_table_presence');
        });
    }
};
