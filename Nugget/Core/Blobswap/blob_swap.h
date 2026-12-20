//
//  blob_swap.h
//  blobswap
//
//  Created by ruter on 12.12.26.
//
//  Vendored from https://github.com/rooootdev/blobswap (GPL-3.0), which in turn
//  credits lostfnm's hotd0g. GoldenNugget keeps the public surface unchanged:
//  the app still talks to Hotd0gShim, and the shim prefers this backend when a
//  carrier bookmark has been configured.
//

#import <Foundation/Foundation.h>

extern int64_t sandbox_extension_consume(const char *token);
extern char *sandbox_extension_issue_file(const char *extension_class, const char *path, uint32_t flags);


bool bs_grant(const char *target);
void bs_set_carrier(NSData *bm);
