#import "Input.h"
// Supply only the Finder pasteboard selectors exercised by the drop target.
// No system or user pasteboard is read in this test.
@interface GLFixtureBoard:NSObject
@property(nonatomic,strong) NSArray<NSURL *> *urls;
@property(nonatomic) BOOL oldStyle;
@end
@implementation GLFixtureBoard
- (NSArray *)readObjectsForClasses:(NSArray *)types options:(NSDictionary *)options {
    return self.oldStyle ? @[] : self.urls;
}
- (id)propertyListForType:(NSString *)type {
    return [type isEqualToString:@"NSFilenamesPboardType"] ? [self.urls valueForKey:@"path"] : nil;
}
@end
@interface GLFixtureDrag:NSObject
@property(nonatomic,strong) GLFixtureBoard *draggingPasteboard;
@property(nonatomic) NSDragOperation draggingSourceOperationMask;
@property(nonatomic) NSInteger numberOfValidItemsForDrop;
@end
@implementation GLFixtureDrag
@end
id<NSDraggingInfo> GLTestDrag(NSArray<NSURL *> *urls, NSDragOperation mask, BOOL legacy) {
    GLFixtureDrag *drag=[GLFixtureDrag new];
    GLFixtureBoard *board=[GLFixtureBoard new];
    board.urls=urls;board.oldStyle=legacy;
    drag.draggingPasteboard=board;drag.draggingSourceOperationMask=mask;
    return (id<NSDraggingInfo>)drag;
}
