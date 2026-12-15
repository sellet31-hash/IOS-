#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ABShopeeMarket : NSObject
@property (nonatomic, copy) NSString *bundleIdentifier;
@property (nonatomic, copy) NSString *name;
@end

@interface ABShopeeMarkets : NSObject
+ (NSArray<ABShopeeMarket *> *)countries;
+ (NSString *)countryList;
@end

NS_ASSUME_NONNULL_END
