# Shows how the published Firestore rules differ from firestore.rules (read only).
set -e
tok=$(gcloud auth print-access-token)
api=https://firebaserules.googleapis.com/v1/projects/sellorganise-6878f
get() { curl -s -H "Authorization: Bearer $tok" -H 'x-goog-user-project: sellorganise-6878f' "$1"; }
name=$(get $api/releases/cloud.firestore | python3 -c 'import json,sys;print(json.load(sys.stdin)["rulesetName"])')
get https://firebaserules.googleapis.com/v1/$name | python3 -c 'import json,sys;print(json.load(sys.stdin)["source"]["files"][0]["content"],end="")' > /tmp/live.rules
diff /tmp/live.rules firestore.rules && echo SAME-RULES || true
