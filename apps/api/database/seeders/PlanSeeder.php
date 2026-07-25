<?php

namespace Database\Seeders;

use App\Models\Plan;
use Illuminate\Database\Seeder;

class PlanSeeder extends Seeder
{
    /**
     * Subscription plans catalog (managed at /plans). Mirrors the landing tiers
     * so the two stay consistent. Idempotent: safe to re-run.
     */
    public function run(): void
    {
        $plans = [
            [
                'name' => 'Menu Starter',
                'name_ar' => 'باقة القائمة',
                'subtitle_en' => 'Best for small cafes and restaurants that need a clean QR menu.',
                'subtitle_ar' => 'الأنسب للمقاهي والمطاعم الصغيرة التي تحتاج قائمة QR أنيقة.',
                'price' => 0, // Free (0 = free; null = custom / contact us)
                'price_yearly' => 0,
                'currency' => 'EGP',
                'is_recommended' => false,
                'sort_order' => 1,
                // Digital menu only — no ordering of any kind.
                'feature_keys' => ['qr_menu'],
            ],
            [
                'name' => 'Menu Plus',
                'name_ar' => 'باقة القائمة بلس',
                'subtitle_en' => 'Best for restaurants that want customers to order directly from the menu.',
                'subtitle_ar' => 'الأنسب للمطاعم التي تريد أن يطلب العملاء مباشرة من القائمة.',
                'price' => 749.00,
                'price_yearly' => 7490.00, // 2 months free
                'currency' => 'EGP',
                'is_recommended' => true,
                'sort_order' => 2,
                // WhatsApp ordering: cart hands off to WhatsApp. No order
                // management dashboard or customer tracking.
                'feature_keys' => ['qr_menu', 'whatsapp_ordering', 'pickup', 'delivery'],
            ],
            [
                'name' => 'Restaurant Pro',
                'name_ar' => 'باقة المطعم برو',
                'subtitle_en' => 'Best for restaurants that need a more complete ordering and management setup.',
                'subtitle_ar' => 'الأنسب للمطاعم التي تحتاج إعداداً أكمل للطلب والإدارة.',
                'price' => null, // Custom pricing (contact us)
                'price_yearly' => null,
                'currency' => 'EGP',
                'is_recommended' => false,
                'sort_order' => 3,
                // Full system ordering: durable orders, customer tracking, table
                // service and analytics. Feature::resolve pulls in prerequisites
                // (table_management→dine_in, bill_requests→table_management,
                // customer_tracking→system_ordering).
                'feature_keys' => [
                    'qr_menu', 'whatsapp_ordering', 'system_ordering', 'customer_tracking',
                    'table_management', 'bill_requests', 'internal_reviews', 'product_analytics',
                    'dine_in', 'pickup', 'delivery', 'multi_branch',
                ],
            ],
        ];

        foreach ($plans as $data) {
            Plan::updateOrCreate(['name' => $data['name']], $data);
        }

        $this->command?->info('Seeded '.count($plans).' subscription plans.');
    }
}
