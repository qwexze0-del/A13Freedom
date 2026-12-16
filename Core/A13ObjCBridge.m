#import "A13ObjCBridge.h"
#import <objc/runtime.h>

@implementation A13ObjCBridge

+ (NSUInteger)registeredClassCount {
    int count = objc_getClassList(NULL, 0);
    return count > 0 ? (NSUInteger)count : 0;
}

+ (NSArray<NSString *> *)sampleLoadedBundleIdentifiers:(NSUInteger)limit {
    NSMutableArray<NSString *> *items = [NSMutableArray array];
    NSArray<NSBundle *> *frameworks = [NSBundle allFrameworks];
    for (NSBundle *bundle in frameworks) {
        if (items.count >= limit) {
            break;
        }
        NSString *ident = bundle.bundleIdentifier ?: bundle.bundlePath.lastPathComponent;
        if (ident.length > 0) {
            [items addObject:ident];
        }
    }
    return [items copy];
}

@end
