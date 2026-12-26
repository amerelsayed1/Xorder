<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Guest paging per till (docs/features/guest-paging-per-terminal, D7): each till's
 * counter QR carries a random token instead of any id. Additive: a nullable
 * column, then every existing till gets its own token so the dashboard never
 * has to write one while only reading.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('pos_terminals', function (Blueprint $table) {
            $table->string('pager_token', 40)->nullable()->unique();
        });

        DB::table('pos_terminals')->whereNull('pager_token')->orderBy('id')->select('id')
            ->chunkById(200, function ($rows) {
                foreach ($rows as $row) {
                    DB::table('pos_terminals')->where('id', $row->id)
                        ->update(['pager_token' => Str::random(40)]);
                }
            });
    }

    public function down(): void
    {
        Schema::table('pos_terminals', function (Blueprint $table) {
            $table->dropUnique(['pager_token']);
            $table->dropColumn('pager_token');
        });
    }
};
