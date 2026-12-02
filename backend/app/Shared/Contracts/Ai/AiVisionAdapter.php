<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

/** Actual transport capability, separate from a model catalogue's acceptsImages flag. */
interface AiVisionAdapter extends AiModelAdapter {}
