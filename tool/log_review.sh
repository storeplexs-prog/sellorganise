#!/bin/bash
# The two-weekly security review (run in Cloud Shell). Prints counts and who
# changed settings; never prints log messages, which could hold order data.
P=sellorganise-6878f
echo "== Errors in the last 14 days, by service"
gcloud logging read 'severity>=ERROR' --project=$P --freshness=14d --limit=2000 \
  --format='value(resource.labels.service_name,resource.type)' | sort | uniq -c
echo "== Settings changes in the last 14 days: who and what"
gcloud logging read 'logName:"cloudaudit.googleapis.com%2Factivity"' --project=$P --freshness=14d --limit=200 \
  --format='value(protoPayload.authenticationInfo.principalEmail,protoPayload.methodName)' | sort | uniq -c
echo "== Log retention (days)"
gcloud logging buckets describe _Default --location=global --project=$P --format='value(retentionDays)'
