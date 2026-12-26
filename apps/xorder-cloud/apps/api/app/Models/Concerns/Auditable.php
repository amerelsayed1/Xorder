<?php

namespace App\Models\Concerns;

use App\Services\AuditLogger;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Str;

/**
 * Automatically records created / updated / deleted events for a model into the
 * audit log. Opt in by `use Auditable;` on the model.
 *
 * Override points:
 *  - $auditExclude          extra attributes to omit from change diffs
 *  - auditActionPrefix()    dotted action namespace (default: snake_case class)
 *  - auditRestaurantId()    tenant scope (default: $this->restaurant_id)
 *  - auditActorRoleFallback() role to stamp when no user is authenticated
 *                             (e.g. Order → 'CUSTOMER' for diner-placed orders)
 */
trait Auditable
{
    public static function bootAuditable(): void
    {
        static::created(fn ($model) => $model->recordAuditEvent('created'));
        static::updated(fn ($model) => $model->recordAuditEvent('updated'));
        static::deleted(fn ($model) => $model->recordAuditEvent('deleted'));
    }

    protected function recordAuditEvent(string $event): void
    {
        $properties = null;

        if ($event === 'updated') {
            $changes = $this->auditChanges();
            if (empty($changes)) {
                return; // no auditable attribute actually changed
            }
            $properties = ['changes' => $changes];
        }

        // A tenant-root deleting itself (a Restaurant): by the time the delete
        // fires, its row is gone, so a restaurant_id FK back to it would dangle
        // and abort the transaction. Scope that one record to the platform
        // (null) — the id is still preserved in auditable_id, which has no FK.
        $restaurantId = $this->auditRestaurantId();
        if ($event === 'deleted' && $this->auditIsTenantRoot()) {
            $restaurantId = null;
        }

        $opts = [
            'restaurant_id' => $restaurantId,
            'auditable' => $this,
            'description' => $this->auditDescription($event),
            'properties' => $properties,
        ];

        // Diner-driven writes (e.g. an order placed on the public menu) have no
        // authenticated user; stamp the fallback role so they read as "Customer".
        // A till's write has no user either, but it is not a diner's: the
        // terminal is on the request, and AuditLogger names it (and the acting
        // cashier) instead — a POS sale used to read "created — Customer"
        // (S4-1, 16 Oct 2026).
        // A waiter's round (XORD-132) is not a diner's either: AuditLogger names
        // the waiter signed in on the wire.
        if (! Auth::check() && AuditLogger::requestTerminal() === null && AuditLogger::requestWaiter() === null
            && ($role = $this->auditActorRoleFallback())) {
            $opts['actor_role'] = $role;
        }

        AuditLogger::record($this->auditActionPrefix().'.'.$event, $opts);
    }

    protected function auditActionPrefix(): string
    {
        return Str::snake(class_basename(static::class));
    }

    public function auditRestaurantId(): ?int
    {
        return $this->restaurant_id ?? null;
    }

    /**
     * Whether this model IS the tenant (a Restaurant) rather than a row owned
     * by one. Tenant-root deletions can't reference themselves via the
     * restaurant_id FK, so the trait nulls that column for them.
     */
    protected function auditIsTenantRoot(): bool
    {
        return false;
    }

    protected function auditActorRoleFallback(): ?string
    {
        return null;
    }

    /**
     * @return array<string, array{old: mixed, new: mixed}>
     */
    protected function auditChanges(): array
    {
        $excluded = $this->auditExcludedAttributes();

        $changes = [];
        foreach ($this->getChanges() as $key => $new) {
            if (in_array($key, $excluded, true)) {
                continue;
            }
            $changes[$key] = ['old' => $this->getOriginal($key), 'new' => $new];
        }

        return $changes;
    }

    /**
     * Attributes the change diff never records.
     *
     * Everything the model hides from serialisation is excluded too: a column
     * that must not leave through JSON must not leave through the audit log
     * either. The two lists had drifted — the cashier PIN's salt and hash, and
     * a terminal's device-token hash, were being written to the activity file
     * on every "updated" event, where anyone with audit.view could read them
     * and recover a four-digit PIN offline (found 16 Oct 2026).
     *
     * @return list<string>
     */
    public function auditExcludedAttributes(): array
    {
        return array_values(array_unique(array_merge(
            ['id', 'created_at', 'updated_at', 'password', 'remember_token'],
            $this->getHidden(),
            $this->auditExclude ?? [],
        )));
    }

    protected function auditLabel(): string
    {
        return $this->name ?? $this->name_en ?? $this->title ?? '#'.$this->getKey();
    }

    protected function auditDescription(string $event): string
    {
        $noun = Str::headline(class_basename(static::class));

        return sprintf('%s "%s" %s', $noun, $this->auditLabel(), $event);
    }
}
