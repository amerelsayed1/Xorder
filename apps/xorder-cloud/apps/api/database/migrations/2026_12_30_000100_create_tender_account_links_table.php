<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * payment-method-multiple-accounts (extends XORD-015): the accounts a payment
 * method may pay into. Card can be linked to CIB and to Elahly.
 *
 * One row per (payment method, account). A link has no branch of its own: an
 * account is already shared or tied to one branch, and that decides where it
 * is offered. Which linked account is the default stays in
 * `tender_account_defaults`, untouched — that table and its unique key are
 * live, so this is a new table beside it and not a flag on it.
 *
 * No column of the unique key is nullable, so a plain UNIQUE works on SQLite
 * and on PostgreSQL alike. `financial_account_id` has no on-delete action — an
 * account is never deleted, only deactivated.
 *
 * Additive. The backfill links every account that is already a default, so
 * "the default is one of the linked accounts" holds from the first moment. It
 * reads `tender_account_defaults` once: at most (methods × branches) rows per
 * restaurant.
 */
return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('tender_account_links')) {
            return;
        }

        Schema::create('tender_account_links', function (Blueprint $table) {
            $table->id();
            $table->foreignId('restaurant_id')->constrained()->cascadeOnDelete();
            $table->foreignId('tender_type_id')->constrained('tender_types')->cascadeOnDelete();
            $table->foreignId('financial_account_id')->constrained('financial_accounts');
            $table->timestamps();

            $table->unique(['tender_type_id', 'financial_account_id'], 'tender_account_links_method_account_unique');
            $table->index('financial_account_id');
        });

        $now = now();

        DB::table('tender_account_defaults')
            ->select('restaurant_id', 'tender_type_id', 'financial_account_id')
            ->distinct()
            ->orderBy('tender_type_id')
            ->orderBy('financial_account_id')
            ->get()
            ->chunk(500)
            ->each(function ($rows) use ($now): void {
                DB::table('tender_account_links')->insert($rows->map(fn ($row) => [
                    'restaurant_id' => $row->restaurant_id,
                    'tender_type_id' => $row->tender_type_id,
                    'financial_account_id' => $row->financial_account_id,
                    'created_at' => $now,
                    'updated_at' => $now,
                ])->all());
            });
    }

    public function down(): void
    {
        Schema::dropIfExists('tender_account_links');
    }
};
