<?php

namespace App\Http\Controllers\Public;

use App\Http\Controllers\Controller;
use App\Http\Resources\PlanResource;
use App\Models\Plan;
use Illuminate\Http\JsonResponse;

class PlanController extends Controller
{
    /**
     * Active subscription plans for the public landing pricing section.
     *
     * The plans catalog (managed at /plans) is the single source of truth for
     * the marketing pricing cards — names, prices, recommended badge, and the
     * feature list are all derived from here.
     */
    public function index(): JsonResponse
    {
        $plans = Plan::query()
            ->where('is_active', true)
            ->orderBy('sort_order')
            ->orderBy('id')
            ->get();

        return PlanResource::collection($plans)->response();
    }
}
