#ifndef MILYAN_CORE_H
#define MILYAN_CORE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Bộ xử lý reverb Freeverb. Tạo bằng milyan_reverb_create(), giải phóng bằng
   milyan_reverb_destroy(). Gọi trên luồng real-time âm thanh. */
typedef struct MilyanReverb MilyanReverb;

MilyanReverb *milyan_reverb_create(void);
void milyan_reverb_destroy(MilyanReverb *dsp);

/* Khởi tạo/dựng lại bộ lọc theo định dạng âm thanh.
   Trả về 1 nếu hỗ trợ (Float32, 1-2 kênh), 0 nếu không. */
int milyan_reverb_prepare(MilyanReverb *dsp, double sample_rate, int channels, int interleaved);

/* Audio không đan kênh (planar): left/right trỏ tới hai buffer riêng,
   right = NULL cho mono. frames = số mẫu mỗi kênh. */
void milyan_reverb_process_planar(MilyanReverb *dsp,
                                  float *left, float *right,
                                  intptr_t frames,
                                  float wet, float room, float damping);

/* Audio đan kênh: data là buffer liên tục interleaved, channels = 1 hoặc 2. */
void milyan_reverb_process_interleaved(MilyanReverb *dsp,
                                       float *data,
                                       intptr_t frames, int channels,
                                       float wet, float room, float damping);

#ifdef __cplusplus
}
#endif

#endif /* MILYAN_CORE_H */
