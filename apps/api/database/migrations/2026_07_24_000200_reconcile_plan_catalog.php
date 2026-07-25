<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * Make the plans catalog the single source of truth for landing pricing:
     * backfill the bilingual names, subtitles, yearly price and recommended flag
     * onto the three canonical plans, and drop the unused Arabic-named duplicates
     * that predate the seeder (they were never assigned to any restaurant).
     */
    public function up(): void
    {
        $canonical = [
            'Menu Starter' => [
                'name_ar' => 'باقة القائمة',
                'subtitle_en' => 'Best for small cafes and restaurants that need a clean QR menu.',
                'subtitle_ar' => 'الأنسب للمقاهي والمطاعم الصغيرة التي تحتاج قائمة QR أنيقة.',
                // 0 = free (distinct from a null "custom / contact us" price).
                'price' => 0,
                'price_yearly' => 0,
                'is_recommended' => false,
                'sort_order' => 1,
            ],
            'Menu Plus' => [
                'name_ar' => 'باقة القائمة بلس',
                'subtitle_en' => 'Best for restaurants that want customers to order directly from the menu.',
                'subtitle_ar' => 'الأنسب للمطاعم التي تريد أن يطلب العملاء مباشرة من القائمة.',
                'price' => 749,
                'price_yearly' => 7490, // 2 months free
                'is_recommended' => true,
                'sort_order' => 2,
            ],
            'Restaurant Pro' => [
                'name_ar' => 'باقة المطعم برو',
                'subtitle_en' => 'Best for restaurants that need a more complete ordering and management setup.',
                'subtitle_ar' => 'الأنسب للمطاعم التي تحتاج إعداداً أكمل للطلب والإدارة.',
                // Null price = custom / contact-us pricing.
                'price' => null,
                'price_yearly' => null,
                'is_recommended' => false,
                'sort_order' => 3,
            ],
        ];

        foreach ($canonical as $name => $data) {
            DB::table('plans')->where('name', $name)->update($data);
        }

        // Retire the orphaned Arabic-named plans — but never delete one that a
        // restaurant is actually assigned to (defensive; they aren't in use).
        $orphans = ['منيو البدايه', 'المنيو النامي', 'المنيو الاحترافي'];
        $inUse = DB::table('restaurants')->whereIn('subscription_plan', $orphans)->pluck('subscription_plan')->all();

        DB::table('plans')
            ->whereIn('name', $orphans)
            ->whereNotIn('name', $inUse ?: ['__none__'])
            ->delete();
    }

    public function down(): void
    {
        // One-way data reconciliation — the deleted duplicates are not restored.
    }
};
