<?php

// Replaces the config.php of the image, which only has these two settings.
define('ENABLE_URL_REWRITE', true);
define('LOG_DRIVER', 'system');

// The address of the visitors, for the captcha after 3 failed logins and the list of the last logins.
// Not from the environment: the image forces TRUSTED_PROXY_HEADERS there to begin with X-Real-IP, where
// its nginx writes the address of Traefik, the same for everybody.
define('TRUSTED_PROXY_HEADERS', 'HTTP_X_FORWARDED_FOR');
define('TRUSTED_PROXY_NETWORKS', '10.42.0.0/16');
