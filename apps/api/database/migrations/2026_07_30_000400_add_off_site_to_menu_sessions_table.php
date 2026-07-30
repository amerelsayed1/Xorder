<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Result of the optional table-presence (geofence) check for the session:
     * true = the device was not confirmed near the branch, false = confirmed
     * on-site, null = geofence not evaluated (restaurant hasn't enabled it).
     */
    public function up(): void
    {
        Schema::table('menu_sessions', function (Blueprint $table) {
            $table->boolean('off_site')->nullable()->after('expires_at');
        });
    }

    public function down(): void
    {
        Schema::table('menu_sessions', function (Blueprint $table) {
            $table->dropColumn('off_site');
        });
    }
};
