<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Flag dine-in orders that a diner may have placed off-premises (from a
     * shared/old QR link or under an unrecognised phone) so staff can verify
     * them before acting. `review_reason` is a machine code (new_customer /
     * no_phone / stale_session); null = trusted, needs no check. `reviewed_at`
     * is stamped when staff clear the flag.
     */
    public function up(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->string('review_reason', 32)->nullable()->after('menu_session_id');
            $table->timestamp('reviewed_at')->nullable()->after('review_reason');
        });
    }

    public function down(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->dropColumn(['review_reason', 'reviewed_at']);
        });
    }
};
