#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface A13ObjCBridge : NSObject

+ (NSUInteger)registeredClassCount;
+ (NSArray<NSString *> *)sampleLoadedBundleIdentifiers:(NSUInteger)limit;

@end

NS_ASSUME_NONNULL_END
