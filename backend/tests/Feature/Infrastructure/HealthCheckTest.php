<?php

declare(strict_types=1);

use App\Shared\Contracts\Health\HealthCheck;

it('responds on the health endpoint when all dependencies are up', function (): void {
    $this->get('/up')->assertOk();
});

it('fails the health endpoint when a dependency is down', function (): void {
    $this->app->bind('failing-check', fn() => new class implements HealthCheck {
        public function name(): string
        {
            return 'failing';
        }

        public function check(): void
        {
            throw new RuntimeException('connection refused');
        }
    });
    $this->app->tag(['failing-check'], HealthCheck::TAG);

    $this->withoutExceptionHandling([RuntimeException::class]);

    $this->get('/up')->assertServerError();
});
