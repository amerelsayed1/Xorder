<?php

namespace App\Services;

use App\Models\Charge;
use App\Models\PosMoneyRevision;
use App\Models\Restaurant;
use App\Models\TaxRule;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Facades\DB;

/**
 * tax-change-safety (BR-2a): the versions of a restaurant's money settings.
 *
 * Every save or delete of a `TaxRule` or `Charge` calls record() from the
 * model's own hooks (registerHooks), inside the write's transaction, so no
 * writer (a controller, a seeder, a script) can leave a revision describing
 * rules that are no longer the live ones. A version is the raw rows, so a sale
 * can later be priced with the settings its till's shift opened with. Numbers
 * are taken holding a lock on the restaurant row, so two writes never take the
 * same one. A write through the query builder (`DB::table`) bypasses the hooks:
 * nothing in `app/` does that to these tables.
 */
class PosMoneyRevisions
{
    /** Wire the model events. Called once from AppServiceProvider::boot(). */
    public static function registerHooks(): void
    {
        $record = function (Model $model): void {
            if ($model->restaurant_id !== null) {
                app(self::class)->record((int) $model->restaurant_id);
            }
        };

        foreach ([TaxRule::class, Charge::class] as $class) {
            $class::saved($record);
            $class::deleted($record);
        }
    }

    /**
     * The restaurant's current revision; revision 1 is created on first read.
     * Read without a lock (every till's bundle asks); the lock is taken only to
     * create revision 1.
     */
    public function current(int $restaurantId): PosMoneyRevision
    {
        return $this->latest($restaurantId) ?? DB::transaction(function () use ($restaurantId) {
            $this->lock($restaurantId);

            return $this->latest($restaurantId) ?? $this->append($restaurantId, 1, $this->snapshot($restaurantId));
        });
    }

    /**
     * After a write to the restaurant's tax rules or charges: a new revision
     * when the rows differ from the latest one, the latest one otherwise (a
     * save that changed nothing moves no till).
     */
    public function record(int $restaurantId): PosMoneyRevision
    {
        return DB::transaction(function () use ($restaurantId) {
            $this->lock($restaurantId);

            $rules = $this->snapshot($restaurantId);
            $latest = $this->latest($restaurantId);
            if ($latest !== null && $this->same($latest->rules, $rules)) {
                return $latest;
            }

            if ($latest !== null) {
                $latest->forceFill(['superseded_at' => now()])->save();
            }

            return $this->append($restaurantId, ($latest?->revision ?? 0) + 1, $rules);
        });
    }

    /** A revision of this restaurant by number, or null (never another tenant's). */
    public function find(int $restaurantId, int $revision): ?PosMoneyRevision
    {
        return PosMoneyRevision::withoutGlobalScopes()
            ->where('restaurant_id', $restaurantId)->where('revision', $revision)->first();
    }

    /**
     * The restaurant's tax rules and charges as stored: every column the
     * pricing engine reads, ordered as it reads them.
     *
     * @return array{tax_rules: list<array<string,mixed>>, charges: list<array<string,mixed>>}
     */
    public function snapshot(int $restaurantId): array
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

    private function lock(int $restaurantId): void
    {
        // FOR NO KEY UPDATE, not FOR UPDATE: the tax_rules / charges row this
        // write just inserted holds a KEY SHARE lock on the restaurant (their
        // foreign key), which FOR UPDATE would wait on, so two concurrent
        // saves for one restaurant would deadlock. NO KEY UPDATE does not
        // conflict with KEY SHARE and still serialises the revision numbers.
        // SQLite ignores the clause (one writer at a time anyway).
        Restaurant::query()->whereKey($restaurantId)->lock('for no key update')->first(['id']);
    }

    private function latest(int $restaurantId): ?PosMoneyRevision
    {
        return PosMoneyRevision::withoutGlobalScopes()
            ->where('restaurant_id', $restaurantId)->orderByDesc('revision')->first();
    }

    /** @param  array<string,mixed>  $rules */
    private function append(int $restaurantId, int $revision, array $rules): PosMoneyRevision
    {
        $row = new PosMoneyRevision;
        $row->forceFill([
            'restaurant_id' => $restaurantId,
            'revision' => $revision,
            'rules' => $rules,
        ])->save();

        return $row;
    }

    /** Equal rows, whatever the driver handed back for a number or a boolean. */
    private function same(array $a, array $b): bool
    {
        $norm = fn (array $rules) => json_encode(array_map(
            fn (array $rows) => array_map(fn (array $row) => array_map(
                fn ($v) => is_bool($v) ? (int) $v : (is_numeric($v) && ! is_string($v) ? $v + 0 : $v),
                $row,
            ), $rows),
            $rules,
        ));

        return $norm($a) === $norm($b);
    }
}
