#import <AppKit/AppKit.h>
int main(int argc,char **argv){@autoreleasepool{
 NSImage *im=[[NSImage alloc]initWithContentsOfFile:@"ember/Ember.svg"];
 if(!im)return 1;
 for(int pt=16;pt<=512;pt*=2)if(pt!=64)for(int scale=1;scale<=2;scale++){
 int n=pt*scale;
 NSBitmapImageRep *buf=[[NSBitmapImageRep alloc]initWithBitmapDataPlanes:nil pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
 NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:buf];
 [im drawInRect:NSMakeRect(0,0,n,n)];
 NSGraphicsContext.currentContext=nil;
 NSString *file=[NSString stringWithFormat:@"%s/icon_%dx%d%@.png",argv[1],pt,pt,scale==2?@"@2x":@""];
 if(![[buf representationUsingType:NSBitmapImageFileTypePNG properties:@{}]writeToFile:file atomically:YES])return 2;
 }
}}
