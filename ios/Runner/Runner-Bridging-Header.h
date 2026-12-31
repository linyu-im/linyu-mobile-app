#import "GeneratedPluginRegistrant.h"

#if __has_include(<flutter_webrtc/FlutterWebRTCPlugin.h>)
#import <flutter_webrtc/FlutterWebRTCPlugin.h>
#import <flutter_webrtc/FlutterRTCVideoPlatformViewController.h>
#else
@import flutter_webrtc;
#endif

// Reuse flutter_webrtc's AVSampleBufferDisplayLayer renderer. The negative
// view identifier keeps this sink separate from Flutter's platform views.
static inline FlutterRTCVideoPlatformViewController *_Nullable
LinyuCallRenderer(NSObject<FlutterBinaryMessenger> *_Nonnull messenger, NSString *_Nonnull trackId) {
  RTCMediaStreamTrack *track = [[FlutterWebRTCPlugin sharedSingleton] trackForId:trackId
                                                              peerConnectionId:nil];
  if (![track isKindOfClass:RTCVideoTrack.class]) return nil;
  FlutterRTCVideoPlatformViewController *renderer =
      [[FlutterRTCVideoPlatformViewController alloc] initWithMessenger:messenger
                                                       viewIdentifier:-1
                                                                frame:CGRectMake(0, 0, 240, 360)];
  renderer.videoTrack = (RTCVideoTrack *)track;
  return renderer;
}
