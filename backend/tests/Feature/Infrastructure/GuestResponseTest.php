<?php

declare(strict_types=1);

it('answers a guest with 401 problem details even without Accept: application/json', function (): void {
    $this->get('/api/v1/bootstrap')
        ->assertStatus(401)
        ->assertHeader('Content-Type', 'application/problem+json')
        ->assertJsonPath('code', 'unauthenticated');
});
