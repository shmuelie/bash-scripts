#!/usr/bin/env node
'use strict';

// Only public Azure origin shapes with unambiguous segments.
var fs = require('fs');
var url = fs.readFileSync(0, 'utf8');
var match, username = '', organization = '', project = '', repository = '', projectOmitted = false;
if (!/[\s\\]/u.test(url)) {
    match = /^https:\/\/(?:([^@/:?#]+)@)?dev\.azure\.com\/([^/]+)\/(?:DefaultCollection\/)?(?:([^/]+)\/)?_git\/([^/]+)\/?$/i.exec(url) ||
        /^https:\/\/(?:([^@/:?#]+)@)?([a-z0-9](?:[a-z0-9-]*[a-z0-9])?)\.visualstudio\.com\/(?:DefaultCollection\/)?(?:([^/]+)\/)?_git\/([^/]+)\/?$/i.exec(url);
    if (match) {
        username = match[1] || '';
        organization = match[2];
        project = match[3] || '';
        repository = match[4];
        projectOmitted = !project;
    } else {
        match = /^(?:git@ssh\.dev\.azure\.com:|ssh:\/\/git@ssh\.dev\.azure\.com\/)v3\/([^/]+)\/([^/]+)\/([^/]+)\/?$/i.exec(url);
        if (match) {
            organization = match[1];
            project = match[2];
            repository = match[3];
        }
    }
}
if (!match) process.exit(1);

function decodeSegment(raw, extraForbidden) {
    if (/%(?![0-9a-f]{2})/i.test(raw)) throw new Error('invalid escape');
    var decoded = decodeURIComponent(raw);
    if (!decoded || decoded !== decoded.trim() || extraForbidden.test(decoded)) {
        throw new Error('ambiguous segment');
    }
    return decoded;
}

var segments;
try {
    if (username) {
        decodeSegment(username, /[/\\:?#\p{Cc}\p{Cf}\p{Zl}\p{Zp}\uFFFD]/u);
    }
    var rawSegments = [organization, projectOmitted ? repository : project, repository];
    segments = rawSegments.map(function (segment) {
        var decoded = decodeSegment(segment, /[/\\?#\p{Cc}\p{Cf}\p{Zl}\p{Zp}\uFFFD]/u);
        if (decoded === '.' || decoded === '..') throw new Error('dot segment');
        return decoded;
    });
} catch (_) {
    process.exit(1);
}
if (!/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/i.test(segments[0])) process.exit(1);
segments[0] = segments[0].toLowerCase();
segments[2] = segments[2].replace(/\.git$/i, '');
if (!segments[2].trim() || segments[2] === '.' || segments[2] === '..') process.exit(1);
if (projectOmitted) segments[1] = segments[2];
process.stdout.write(segments.join('/') + '\n');
