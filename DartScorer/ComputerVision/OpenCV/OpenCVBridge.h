// OpenCV-Brücke (Objective-C++). Nur aktiv, wenn opencv2.xcframework eingebunden und
// das Build-Setting `SWIFT_ACTIVE_COMPILATION_CONDITIONS` den Eintrag `OPENCV` enthält.
// Siehe Docs/SPEZIFIKATION.md, Abschnitt „OpenCV-Integration“.

#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>

NS_ASSUME_NONNULL_BEGIN

@interface OCVHomographyResult : NSObject
/// 9 Werte, zeilenweise (row-major), oder leer bei Fehler.
@property (nonatomic, copy) NSArray<NSNumber *> *matrix;
/// Inlier-Maske, gleiche Länge wie die Eingabepunkte.
@property (nonatomic, copy) NSArray<NSNumber *> *inlierMask;
@end

@interface OpenCVBridge : NSObject

/// cv::findHomography mit USAC_MAGSAC (robuster als klassisches RANSAC).
/// Punkte als flache Arrays [x0, y0, x1, y1, ...].
+ (nullable OCVHomographyResult *)findHomographyFrom:(NSArray<NSNumber *> *)src
                                                  to:(NSArray<NSNumber *> *)dst
                                     reprojThreshold:(double)threshold;

/// Verfeinert Keypoint-Positionen subpixelgenau (cv::cornerSubPix auf der Luma-Ebene).
/// Für Draht-Schnittpunkte am Double-Ring deutlich genauer als die Heatmap-Auflösung.
+ (NSArray<NSNumber *> *)refineCorners:(NSArray<NSNumber *> *)points
                           pixelBuffer:(CVPixelBufferRef)pixelBuffer
                            windowSize:(int)windowSize;

/// Passt eine Ellipse an die Außenkante des Double-Rings an (cv::fitEllipseAMS) –
/// zusätzliche Plausibilitätsprüfung der Homographie.
/// Rückgabe: [cx, cy, a, b, angleDeg] oder leer.
+ (NSArray<NSNumber *> *)fitEllipse:(NSArray<NSNumber *> *)points;

@end

NS_ASSUME_NONNULL_END
