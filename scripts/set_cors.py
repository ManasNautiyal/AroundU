#!/usr/bin/env python3
"""
set_cors.py

Applies the cors.json configuration to the Firebase Storage bucket
(aroundu-f57a3.firebasestorage.app) using google-cloud-storage.

Usage:
    python scripts/set_cors.py
    python scripts/set_cors.py --key path/to/service-account.json
"""

import argparse
import json
import os
import sys
from google.cloud import storage

BUCKET_NAME = "aroundu-f57a3.firebasestorage.app"
CORS_FILE = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "cors.json")

def main():
    parser = argparse.ArgumentParser(description="Configure CORS on Firebase Storage bucket.")
    parser.add_argument("--key", help="Path to service account key JSON file", default=None)
    parser.add_argument("--bucket", help="Storage bucket name", default=BUCKET_NAME)
    args = parser.parse_args()

    key_path = args.key or os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "firebase-key.json")

    print(f"[*] Reading CORS configuration from: {CORS_FILE}")
    with open(CORS_FILE, "r") as f:
        cors_config = json.load(f)

    print(f"[*] Connecting to Google Cloud Storage (Bucket: {args.bucket})...")
    try:
        if os.path.exists(key_path):
            client = storage.Client.from_service_account_json(key_path)
            print(f"[*] Authenticated using service account: {key_path}")
        else:
            client = storage.Client(project="aroundu-f57a3")

        bucket = client.get_bucket(args.bucket)
        bucket.cors = cors_config
        bucket.patch()
        print(f"[+] SUCCESS! Successfully applied CORS policy to gs://{args.bucket}/")
        print("[+] Current CORS policy on bucket:")
        print(json.dumps(bucket.cors, indent=2))
    except Exception as e:
        print(f"[-] Error applying CORS: {e}", file=sys.stderr)
        print("\n[!] Quick Alternative via Google Cloud Shell (No local key needed):", file=sys.stderr)
        print(f"    1. Go to https://console.cloud.google.com/?project=aroundu-f57a3", file=sys.stderr)
        print(f"    2. Click the Cloud Shell icon (>_) in the top-right navbar.", file=sys.stderr)
        print(f"    3. Paste and run this one-line command:", file=sys.stderr)
        print(f"       echo '[{{\"origin\": [\"*\"], \"method\": [\"GET\", \"HEAD\"], \"maxAgeSeconds\": 3600}}]' > cors.json && gcloud storage buckets update gs://{args.bucket} --cors-file=cors.json\n", file=sys.stderr)
        sys.exit(1)

if __name__ == "__main__":
    main()
