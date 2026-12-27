#import <ImageIO/ImageIO.h>
#include "../../.runtime/tools/mtmd/mtmd-helper.h"

static NSData *attachment;
static atomic<int> imagePositions;
static NSString *projector(){
    if(loaded<0 || !muse())return nil;
    NSString *path=@(files.at(loaded).c_str());
    NSString *name=path.lastPathComponent;
    NSString *base=@"Muse-Glimmer-1.5-30B-Uncensored";
    if(![name hasPrefix:[base stringByAppendingString:@"-"]])return nil;
    for(NSString *precision in @[@"F16",@"BF16"]){
        NSString *file=[NSString stringWithFormat:@"mmproj-%@-%@.gguf",base,precision];
        NSString *p=[path.stringByDeletingLastPathComponent stringByAppendingPathComponent:file];
        if([NSFileManager.defaultManager fileExistsAtPath:p])return p;
    }
    return nil;
}

static mtmd::bitmap_ptr bitmap(NSData *data){
    auto src=CGImageSourceCreateWithData((__bridge CFDataRef)data,nullptr);
    if(!src)throw runtime_error("Cannot open image. Try PNG or JPEG.");
    NSDictionary *opts=@{(__bridge NSString*)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                         (__bridge NSString*)kCGImageSourceCreateThumbnailWithTransform:@YES,
                         (__bridge NSString*)kCGImageSourceThumbnailMaxPixelSize:@1536};
    auto img=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if(!img)throw runtime_error("Cannot decode image.");
    size_t w=CGImageGetWidth(img),h=CGImageGetHeight(img);
    vector<uint8_t> rgba(w*h*4,255),rgb(w*h*3);
    auto cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    auto c=CGBitmapContextCreate(rgba.data(),w,h,8,w*4,cs,kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if(!c){CGImageRelease(img);throw runtime_error("Cannot allocate image buffer.");}
    CGContextDrawImage(c,CGRectMake(0,0,w,h),img);
    CGContextRelease(c);CGImageRelease(img);
    for(size_t i=0;i<w*h;i++)memcpy(&rgb[3*i],&rgba[4*i],3);
    return mtmd::bitmap_ptr(mtmd_bitmap_init(w,h,rgb.data()));
}

static int evaluateImage(NSData *data,const Tokens &prefix,const Tokens &suffix){
    auto path=projector();
    if(!path)throw runtime_error("Place the matching Muse mmproj beside your GGUF.");
    auto img=bitmap(data);
    auto p=mtmd_context_params_default();
    p.warmup=false;
    mtmd::context_ptr vision(mtmd_init_from_file(path.fileSystemRepresentation,model,p));
    if(!vision || !img)throw runtime_error("Cannot initialize Muse vision. Check the projector.");
    mtmd::input_chunks_ptr chunks(mtmd_input_chunks_init());
    const auto *ptr=img.get();
    const char *marker=mtmd_default_marker();
    mtmd_input_text text{marker,strlen(marker),false,true};
    if(mtmd_tokenize(vision.get(),chunks.get(),&text,&ptr,1))throw runtime_error("Image preprocessing failed.");
    int n=mtmd_helper_get_n_pos(chunks.get());
    if(n<=0 || used()+prefix.size()+n+suffix.size()+2>=llama_n_ctx(ctx))
        throw runtime_error("Image does not fit. Start a new chat or resize the image.");
    if(cancelJob)throw runtime_error("Image cancelled.");
    auto start=prefix;
    for(size_t i=0;i<start.size();i+=512)decode(start.data()+i,min<size_t>(512,start.size()-i));
    llama_pos pos=used(),end=pos;
    if(mtmd_helper_eval_chunks(vision.get(),ctx,chunks.get(),pos,0,512,false,&end))
        throw runtime_error("Muse could not process this image.");
    llama_synchronize(ctx);
    if(used()!=pos+n)throw runtime_error("Unexpected image context size.");
    return used()-pos;
}

static bool attachData(NSData *data){
    if(!projector()){errorText="Load Muse with its matching mmproj first.";return false;}
    if(!data || data.length>64*1024*1024){errorText="Choose an image up to 64 MB.";return false;}
    try{bitmap(data);}
    catch(const exception &e){errorText=e.what();return false;}
    attachment=data;
    return true;
}
static void attachURL(NSURL *url){
    NSNumber *size=nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if(size.unsignedLongLongValue>64*1024*1024){errorText="Choose an image up to 64 MB.";return;}
    attachData([NSData dataWithContentsOfURL:url]);
}
static bool pasteChanged;
static void registerPaste(){
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *e){
        if(!busy && e.window==NSApp.mainWindow && (e.modifierFlags & NSEventModifierFlagCommand) &&
           [e.charactersIgnoringModifiers isEqualToString:@"v"] && projector()){
            auto pb=NSPasteboard.generalPasteboard;
            NSData *d=[pb dataForType:NSPasteboardTypePNG]?:[pb dataForType:NSPasteboardTypeTIFF];
            if(d){errorText.clear();attachData(d);pasteChanged=true;return nil;}
        }
        return e;
    }];
}
