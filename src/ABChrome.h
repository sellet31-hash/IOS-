#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

void ABInstallAppearance(void);
UIImage *ABSymbolImage(NSString *name);
void ABConfigureListImage(UIListContentImageProperties *properties, CGSize size, CGFloat cornerRadius);
UIBackgroundConfiguration *ABHighlightedCellBackground(void);

NS_ASSUME_NONNULL_END
