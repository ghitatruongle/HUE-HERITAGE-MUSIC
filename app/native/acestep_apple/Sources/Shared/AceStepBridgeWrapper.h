#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^GhmAceStepProgressBlock)(NSString * phase, double progress, NSString * message);
typedef BOOL (^GhmAceStepCancelBlock)(void);

@interface GhmAceStepRunner : NSObject

+ (BOOL)isNativeAvailable;
+ (uint64_t)availableMemoryBytes;
+ (void)releaseCache;
+ (NSDictionary<NSString *, id> *)probeBackend;
+ (NSInteger)runWithConfig:(NSDictionary<NSString *, id> *)config
                  progress:(GhmAceStepProgressBlock _Nullable)progressBlock
              shouldCancel:(GhmAceStepCancelBlock _Nullable)cancelBlock
              errorMessage:(NSString * _Nullable * _Nullable)errorMessageOut;

@end

NS_ASSUME_NONNULL_END
