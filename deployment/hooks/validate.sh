#!/bin/bash

set -e

echo "Checking application health"

for i in {1..10}
do
    if curl -fsS http://localhost/health; then
        echo "Application health check successful"
        exit 0
    fi

    sleep 5
done

echo "Application health check failed"

exit 1
