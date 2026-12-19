#!/usr/bin/env bash
# classify.sh OWNER CALENDAR_ID -> rw | ro | ask
# Google's CalDAV doesn't say who may edit a calendar: the account's own
# calendar is editable, subscriptions (holidays: @group.v... or @virtual,
# imported links) are read-only,
# anything else is asked.
owner="${1,,}"
id="${2,,}"
if [[ -n $owner && $id == "$owner" ]]; then
    echo rw
elif [[ $id == *@group.v.calendar.google.com || $id == *@import.calendar.google.com || $id == *@virtual ]]; then
    echo ro
else
    echo ask
fi
