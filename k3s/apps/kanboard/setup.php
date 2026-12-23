<?php

// Creates the tables, or migrates them after an update.
require '/var/www/app/app/common.php';

// A new database comes with the account admin, password admin. Replaced here, before the site opens.
// Once changed, the password lives in the database: the one of the Secret is no longer read.
$users = $container['userModel'];
$admin = $users->getByUsername('admin');

if ($admin && password_verify('admin', $admin['password'])) {
    $password = getenv('ADMIN_PASSWORD');

    if (! $password || ! $users->update(['id' => $admin['id'], 'password' => $password])) {
        fwrite(STDERR, "ERROR: admin still has the default password\n");
        exit(1);
    }
}
