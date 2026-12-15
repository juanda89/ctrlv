#import "TouchPath.h"
#import <UIKit/UIKit.h>

// The shape of XCUIAutomation's XCPointerEventPath and
// XCSynthesizedEventRecord, looked up by name at run time.
@protocol CVPointerEventPath <NSObject>
- (instancetype)initForTouchAtPoint:(CGPoint)point offset:(double)offset;
- (void)moveToPoint:(CGPoint)point atOffset:(double)offset;
- (void)liftUpAtOffset:(double)offset;
@end

@protocol CVSynthesizedEventRecord <NSObject>
- (instancetype)initWithName:(NSString *)name interfaceOrientation:(long long)orientation;
- (void)addPointerEventPath:(id)path;
- (BOOL)synthesizeWithError:(NSError **)error;
@end

@implementation CVTouchPath

+ (BOOL)dragThrough:(NSArray<NSValue *> *)points duration:(NSTimeInterval)duration error:(NSError **)error {
    Class pathClass = NSClassFromString(@"XCPointerEventPath");
    Class recordClass = NSClassFromString(@"XCSynthesizedEventRecord");
    if (pathClass == Nil || recordClass == Nil || points.count < 2) {
        if (error) *error = [NSError errorWithDomain:@"CVTouchPath" code:1 userInfo:@{NSLocalizedDescriptionKey: @"event synthesis unavailable"}];
        return NO;
    }
    id<CVPointerEventPath> path = [(id<CVPointerEventPath>)[pathClass alloc] initForTouchAtPoint:points.firstObject.CGPointValue offset:0];
    NSTimeInterval step = duration / (double)(points.count - 1);
    for (NSUInteger index = 1; index < points.count; index++) {
        [path moveToPoint:points[index].CGPointValue atOffset:step * (double)index];
    }
    [path liftUpAtOffset:duration + 0.05];
    id<CVSynthesizedEventRecord> record = [(id<CVSynthesizedEventRecord>)[recordClass alloc] initWithName:@"swipe typing" interfaceOrientation:UIInterfaceOrientationPortrait];
    [record addPointerEventPath:path];
    return [record synthesizeWithError:error];
}

@end
