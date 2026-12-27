<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * tax-change-safety stage 1: every version of a restaurant's money settings
 * (tax rules and charges), so a sale can be priced with the version its till's
 * shift opened with (BR-2a). `rules` holds the raw rows, not the bundle's
 * reshaped block, so a later engine change can still price an old revision.
 *
 * A new table, so no lock on any existing one. The backfill writes revision 1
 * for each restaurant that has any tax rule or charge (a handful of rows per
 * restaurant); a restaurant with none gets revision 1 on first read
 * (`PosMoneyRevisions::current`). No foreign key, following the other POS
 * tables; tenant reads always filter by `restaurant_id`.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('pos_money_revisions', function (Blueprint $table) {
            $table->id();
            $table->unsignedBigInteger('restaurant_id');
            $table->unsignedInteger('revision');
            $table->json('rules');
            $table->timestamp('created_at')->nullable();
            $table->timestamp('superseded_at')->nullable();

            $table->unique(['restaurant_id', 'revision'], 'pos_money_revisions_restaurant_revision_unique');
        });

        $restaurants = DB::table('tax_rules')->select('restaurant_id')
            ->union(DB::table('charges')->select('restaurant_id'))
            ->pluck('restaurant_id')->unique();

        $now = now();
        foreach ($restaurants as $restaurantId) {
            DB::table('pos_money_revisions')->insert([
                'restaurant_id' => $restaurantId,
                'revision' => 1,
                'rules' => json_encode(self::snapshot((int) $restaurantId)),
                'created_at' => $now,
            ]);
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('pos_money_revisions');
    }

    /**
     * The same shape as PosMoneyRevisions::snapshot, written out here so this
     * migration never changes with the service.
     *
     * @return array{tax_rules: list<array<string,mixed>>, charges: list<array<string,mixed>>}
     */
    private static function snapshot(int $restaurantId): array
    {
        $rows = fn (string $table) => DB::table($table)->where('restaurant_id', $restaurantId)
            ->orderBy('sort_order')->orderBy('id')->get()
            ->map(function ($row) {
                $row = (array) $row;
                unset($row['restaurant_id'], $row['created_at'], $row['updated_at']);
                if (is_string($row['applies_to'] ?? null)) {
                    $row['applies_to'] = json_decode($row['applies_to'], true);
                }

                return $row;
            })->values()->all();

        return ['tax_rules' => $rows('tax_rules'), 'charges' => $rows('charges')];
    }
};
