// Kompiliert nur mit eingebundenem opencv2.xcframework (siehe project.yml, Konfiguration „OpenCV“).
#if __has_include(<opencv2/opencv.hpp>)
#import <opencv2/opencv.hpp>
#import <opencv2/calib3d.hpp>
#import "OpenCVBridge.h"

@implementation OCVHomographyResult
@end

@implementation OpenCVBridge

static std::vector<cv::Point2f> toPoints(NSArray<NSNumber *> *flat) {
    std::vector<cv::Point2f> pts;
    for (NSUInteger i = 0; i + 1 < flat.count; i += 2) {
        pts.emplace_back(flat[i].floatValue, flat[i + 1].floatValue);
    }
    return pts;
}

+ (OCVHomographyResult *)findHomographyFrom:(NSArray<NSNumber *> *)src
                                         to:(NSArray<NSNumber *> *)dst
                            reprojThreshold:(double)threshold {
    auto s = toPoints(src), d = toPoints(dst);
    if (s.size() < 4 || s.size() != d.size()) return nil;
    cv::Mat mask;
    cv::Mat H = cv::findHomography(s, d, cv::USAC_MAGSAC, threshold, mask, 2000, 0.999);
    if (H.empty()) return nil;
    OCVHomographyResult *r = [OCVHomographyResult new];
    NSMutableArray *m = [NSMutableArray arrayWithCapacity:9];
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) [m addObject:@(H.at<double>(i, j))];
    NSMutableArray *inl = [NSMutableArray arrayWithCapacity:s.size()];
    for (int i = 0; i < mask.rows; i++) [inl addObject:@(mask.at<uchar>(i) != 0)];
    r.matrix = m;
    r.inlierMask = inl;
    return r;
}

+ (NSArray<NSNumber *> *)refineCorners:(NSArray<NSNumber *> *)points
                           pixelBuffer:(CVPixelBufferRef)pixelBuffer
                            windowSize:(int)windowSize {
    CVPixelBufferLockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    void *base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0);
    int w = (int)CVPixelBufferGetWidthOfPlane(pixelBuffer, 0);
    int h = (int)CVPixelBufferGetHeightOfPlane(pixelBuffer, 0);
    size_t stride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0);
    cv::Mat luma(h, w, CV_8UC1, base, stride);
    auto pts = toPoints(points);
    if (!pts.empty()) {
        cv::cornerSubPix(luma, pts, cv::Size(windowSize, windowSize), cv::Size(-1, -1),
                         cv::TermCriteria(cv::TermCriteria::EPS + cv::TermCriteria::COUNT, 30, 0.01));
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, kCVPixelBufferLock_ReadOnly);
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:pts.size() * 2];
    for (auto &p : pts) { [out addObject:@(p.x)]; [out addObject:@(p.y)]; }
    return out;
}

+ (NSArray<NSNumber *> *)fitEllipse:(NSArray<NSNumber *> *)points {
    auto pts = toPoints(points);
    if (pts.size() < 5) return @[];
    cv::RotatedRect e = cv::fitEllipseAMS(pts);
    return @[@(e.center.x), @(e.center.y), @(e.size.width / 2), @(e.size.height / 2), @(e.angle)];
}

@end
#endif
