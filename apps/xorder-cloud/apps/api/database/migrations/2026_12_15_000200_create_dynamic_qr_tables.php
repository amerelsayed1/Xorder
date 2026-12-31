<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * QR code builder, part C (docs/features/dynamic-qr): standalone dynamic QR
 * codes. The printed image holds only /q/{code}; where it leads is looked up
 * on every scan, so an owner can retarget a printed code (BR-1 to BR-10).
 *
 * Two new, empty tables: no rewrite or long lock on PostgreSQL. No
 * engine-specific SQL; the same statements run on SQLite in the test suite.
 * Soft deletes keep a deleted code's row, so its code is never issued again.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('dynamic_qrs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->string('code', 16)->unique();
            $table->string('label', 120);
            $table->string('target_type', 16); // menu | table
            $table->foreignId('dining_table_id')->nullable()->constrained('dining_tables')->nullOnDelete();
            $table->boolean('is_active')->default(true);
            $table->foreignId('created_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
            $table->softDeletes();

            $table->index(['restaurant_id', 'is_active']);
        });

        Schema::create('dynamic_qr_scan_days', function (Blueprint $table) {
            $table->id();
            $table->foreignId('dynamic_qr_id')->constrained('dynamic_qrs')->cascadeOnDelete();
            $table->date('day');
            $table->unsignedInteger('scans')->default(0);

            $table->unique(['dynamic_qr_id', 'day']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('dynamic_qr_scan_days');
        Schema::dropIfExists('dynamic_qrs');
    }
};
