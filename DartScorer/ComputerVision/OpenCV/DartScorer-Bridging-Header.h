// Bridging-Header für die optionale OpenCV-Integration.
#if __has_include(<opencv2/opencv.hpp>)
#import "OpenCVBridge.h"
#endif
