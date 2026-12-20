//
//  Hotd0gShim.h
//  hotd0g
//
//  Created by Simon Münch on 7/24/26.
//

/*
     hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
     Copyright (C) 2026 Simon Münch (lostfnm)

     This program is free software: you can redistribute it and/or modify
     it under the terms of the GNU General Public License as published by
     the Free Software Foundation, either version 3 of the License, or
     (at your option) any later version.

     This program is distributed in the hope that it will be useful,
     but WITHOUT ANY WARRANTY; without even the implied warranty of
     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
     GNU General Public License for more details.

     You should have received a copy of the GNU General Public License
     along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#ifndef Hotd0gShim_h
#define Hotd0gShim_h

#import <Foundation/Foundation.h>

void hd_set_logger(void (^log)(NSString *line));

// Swift reaches these through @_silgen_name, which imports an Objective-C
// object return as +1 (owned) and releases it. Without NS_RETURNS_RETAINED
// ARC makes each shim function return an autoreleased +0 dictionary, so Swift
// frees it once and the surrounding autorelease pool frees it again while
// draining (objc_release crash inside Hotd0g.write's autoreleasepool).
NS_RETURNS_RETAINED NSDictionary *hd_connect(void);

// Grants sandbox access to `path` and everything beneath it. Paths under
// /private/var/mobile/Library use the LocalStorage fid=<inode> route (falling
// back to the Library root); Media and Containers use the Photos traversal
// route, then a plain bookmark fallback.
NS_RETURNS_RETAINED NSDictionary *hd_grant_path(NSString *path);

// Legacy bookmark-only entry point kept for diagnostics; forwards to
// hd_grant_path so old callers pick up the working routes too.
NS_RETURNS_RETAINED NSDictionary *hd_grant(NSString *path);

NS_RETURNS_RETAINED NSDictionary *hd_status(NSString *path);
NS_RETURNS_RETAINED NSDictionary *hd_list(NSString *path);
NS_RETURNS_RETAINED NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

NS_RETURNS_RETAINED NSDictionary *hd_identity(void);

// LocalStorage route, fid=<inode>.
NS_RETURNS_RETAINED NSDictionary *hd_fid_grant(NSString *path);
// PhotosFileProvider traversal route, relative traversal.
NS_RETURNS_RETAINED NSDictionary *hd_photos_grant(NSString *path);

// Reads/writes a whole file, granting access to the parent directory first.
NS_RETURNS_RETAINED NSDictionary *hd_read_file(NSString *path);
NS_RETURNS_RETAINED NSDictionary *hd_write_file(NSString *path, NSData *data);

// File flags / immutable lock helpers.
NS_RETURNS_RETAINED NSDictionary *hd_file_flags(NSString *path);
NS_RETURNS_RETAINED NSDictionary *hd_set_file_locked(NSString *path, BOOL locked);

// Running signature diagnostics (entitlements, team ID, provisioning profile).
NS_RETURNS_RETAINED NSDictionary *hd_signing_info(void);

// External sandbox-extension tokens (blobswap/hotd0g helper compatibility).
int64_t hd_consume_token(NSString *token);
NS_RETURNS_RETAINED NSString *hd_issue_token(NSString *path);

// blobswap carrier: a bookmark of a folder the user picked from On My iPhone.
// When one is configured hd_grant_path prefers the blobswap backend and only
// falls back to hotd0g's own carrier if blobswap cannot grant the target.
// Passing nil clears it.
void hd_set_carrier(NSData *bookmark);
BOOL hd_carrier_configured(void);

#endif /* Hotd0gShim_h */
