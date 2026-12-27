#!/bin/bash
set -e

git clone --depth 1 --branch stable https://github.com/flutter/flutter.git /tmp/flutter

/tmp/flutter/bin/flutter config --no-analytics

/tmp/flutter/bin/flutter build web --release \
  --dart-define=API_BASE_URL=https://optiroad-backend.onrender.com/api/v1