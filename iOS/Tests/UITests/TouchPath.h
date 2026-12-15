#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One finger moving through a list of screen points, which is what a swipe
/// over the keyboard is. XCTest's public API only drags in a straight line;
/// this drives the same event synthesis XCTest's own gestures are built on.
@interface CVTouchPath : NSObject
+ (BOOL)dragThrough:(NSArray<NSValue *> *)points duration:(NSTimeInterval)duration error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
