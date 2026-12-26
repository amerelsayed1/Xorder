# QR code builder — test plan (dynamic-qr)

Criterion → test. Cloud tests are PHPUnit on SQLite `:memory:`; web tests are Vitest (`pnpm test` at `apps/xorder-cloud`). "Person" = not provable by an automated test here.

| Criterion | Test |
|---|---|
| BR-11/12 design defaults, contrast, inverted, quiet zone, EC H with logo (AC-17 part) | `tests/Unit/QrDesignTest.php` (10 tests) |
| AC-16 every dashboard code uses the design, same URL | `tests/Feature/QrDesignTest.php::test_every_dashboard_code_uses_the_saved_design_and_keeps_its_url`, `::test_the_bulk_zip_uses_the_design_and_keeps_its_file_names` — compares with `QrCodeService` rendering of the expected URL (no QR decoder, Q2) |
| AC-17 logo embedded, ≤ 20%, EC H | `::test_a_logo_from_the_uploads_disk_is_embedded_with_high_error_correction` |
| BR-14 no remote logo | `::test_a_logo_from_another_website_is_refused_and_never_fetched`, `::test_a_look_alike_uploads_path_on_another_host_is_refused`, `::test_a_missing_restaurant_logo_falls_back_to_no_logo_with_a_warning` |
| AC-25 Brand hero fits every template | Vitest `qrPrint.test.js` `partsFor` (8 tests); browser measurement (TEST_REPORT) |
| AC-26 old design: no tagline, codes unchanged; no layout or footer switch stored (D9, D10) | `Unit\QrDesignTest::test_a_design_saved_before_the_print_text_has_no_tagline_and_the_footer_on`, `::test_an_old_footer_switch_is_dropped`, `::test_a_long_tagline_is_cut_and_an_old_layout_key_is_dropped`, `Feature\QrDesignTest::test_tagline_is_saved_and_the_footer_cannot_be_switched_off`, `::test_the_print_text_never_changes_the_code_image`, `::test_a_long_tagline_is_a_validation_error_and_a_layout_key_is_ignored`; Vitest `partsFor` footer always on |
| D8 3:1 minimum | `Unit\QrDesignTest::test_three_to_one_is_the_minimum_contrast`, `Feature\QrDesignTest::test_a_three_to_one_design_can_be_saved` |
| AC-18 refused, previous kept | `::test_a_low_contrast_or_inverted_design_is_refused_and_the_previous_one_stays`, `::test_the_preview_draws_a_refused_design_and_says_why`, `::test_invalid_values_are_validation_errors` |
| AC-19 scans at 3 × 3 cm on two phones | **Person** |
| AC-20 template data (10 tables, names, current URLs, inactive excluded) | `::test_template_data_lists_active_tables_with_current_urls_and_designed_codes`; layout/pagination `apps/xorder-cloud/apps/web/src/pages/dashboard/qr/qrPrint.test.js`; printed result **person** |
| AC-21 languages (data) | `::test_template_data_follows_the_menu_languages`, `qrPrint.test.js` (texts); Arabic shaping and RTL look **person** |
| AC-22 no URL/token change | `::test_saving_or_resetting_a_design_changes_no_url_or_token` |
| AC-23 settings.view read-only; tables.view prints | `::test_settings_view_only_can_read_and_preview_but_not_save`, `::test_tables_view_only_can_print_designed_table_templates_but_not_change_the_design`, `::test_a_role_with_neither_capability_is_refused` |
| AC-24 reset = today's code | `::test_no_design_output_is_byte_identical_to_the_pre_feature_code` (pre-feature facade call with the old options), `::test_reset_returns_todays_plain_code`, `::test_a_restaurant_without_a_design_gets_todays_plain_codes` |
| Callers that stay plain (Super Admin) | `::test_super_admin_and_public_diner_codes_stay_plain_after_a_design` (Super Admin and the public diner QR; the admin tables JSON export stays plain by reading only) |
| Gates: subscription, feature flag, fillable, tenant | `::test_a_read_only_subscription_cannot_save_the_design`, `::test_qr_menu_switched_off_hides_the_builder_but_not_the_existing_qr_routes`, `::test_the_design_is_never_mass_assignable_through_the_profile`, `::test_a_design_belongs_to_the_signed_in_restaurant_only`, `::test_template_tables_are_this_restaurants_only`, `::test_template_data_without_table_management_has_no_tables` |
| BR-9 audit | `::test_a_design_change_is_audited_with_the_actor`; dynamic codes audited via `Auditable` (by reading, no dedicated test) |
| AC-1, BR-1, BR-2 | `tests/Feature/DynamicQrTest.php::test_creating_a_menu_code_issues_a_unique_short_code_and_its_image`, `::test_a_deleted_code_is_never_issued_again`, `::test_the_short_link_uses_the_menu_domain_without_the_slug` |
| AC-2, BR-3, BR-5 | `::test_scanning_an_active_menu_code_redirects_to_the_current_menu_without_caching`, `::test_a_menu_code_follows_a_slug_change` |
| AC-3, BR-4 | `::test_a_table_code_survives_the_table_token_being_regenerated` |
| AC-4 | `::test_retargeting_takes_effect_on_the_next_scan` |
| AC-5, AC-6, BR-6 | `::test_unknown_disabled_deleted_and_inactive_table_codes_all_answer_the_same_and_count_nothing`, `::test_a_code_whose_table_was_deleted_shows_the_friendly_page` |
| AC-7, BR-7 | `::test_a_browser_scan_counts_and_a_bot_or_preview_does_not` |
| AC-8, BR-8 | `::test_scans_on_two_days_give_one_count_per_day_and_store_nothing_personal`, `::test_a_second_scan_increments_the_day_row_instead_of_adding_one` (sequential; the unique-violation retry for true concurrency is **not** exercised), `::test_scans_are_counted_on_the_restaurants_own_day` |
| AC-9, AC-12 | `::test_another_restaurant_cannot_list_read_retarget_download_or_delete_my_codes`, `::test_a_table_id_sent_alone_to_a_menu_code_is_never_stored`, `::test_a_table_code_can_move_to_another_of_my_tables_but_not_a_rivals`, `::test_another_restaurants_table_cannot_be_a_destination`, `::test_a_table_destination_needs_a_table_and_table_management` |
| AC-10, AC-11 | `::test_settings_view_can_list_but_not_write`, `::test_a_read_only_subscription_refuses_writes` |
| AC-13, BR-10 | `::test_existing_static_routes_are_unchanged` + the existing `DashboardQrTest`, `PagerQrTest`, `TableTest`, `MenuShellTest` |
| AC-14 | `::test_too_many_scans_from_one_address_are_throttled_and_not_counted` |
| AC-15 strings en/ar | `packages/ui/src/i18n/qrb.test.js`; RTL look **person** |

**Gaps (not automated):** real phone scans (AC-19), printed sizes and browser print margins, Arabic shaping in SVG/print, production PNG rendering (gd/imagick on alpine), nginx `/q/` and the external front proxy, PostgreSQL behavior, concurrent scans.
| D11 every code follows the design (Super Admin, public demo, tables JSON export) | `Feature\QrDesignTest::test_super_admin_and_public_codes_follow_the_design`, `::test_the_tables_json_export_uses_the_design`; counter print buttons and table tent link: browser check (TEST_REPORT) |
