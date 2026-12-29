extends "bh_test.gd"
## The recorder's ffmpeg command lines and video size, as Unreal's BH_VideoEncoder builds them.

const BHFfmpeg := preload("res://addons/betahub/recording/bh_ffmpeg.gd")


func run_tests() -> void:
	video_size()
	arguments()


func video_size() -> void:
	test("VideoSize")
	check("1080p fits as it is", BHFfmpeg.video_size(Vector2i(1920, 1080), Vector2i(2000, 1200)), Vector2i(1920, 1080))
	check("4K made smaller, its shape kept", BHFfmpeg.video_size(Vector2i(3840, 2160), Vector2i(2000, 1200)), Vector2i(2000, 1124))
	check("odd sizes made even for yuv420p", BHFfmpeg.video_size(Vector2i(1027, 721), Vector2i(2000, 1200)), Vector2i(1026, 720))


func arguments() -> void:
	test("Arguments")
	var encoder := PackedStringArray(["-c:v", "h264_nvenc", "-preset", "p1"])
	var args := BHFfmpeg.record_arguments(1920, 1080, "rgba", 30, encoder, Vector2i(1920, 1080), "C:/rec", 7)
	var line := " ".join(args)
	check_true("raw frames on stdin", line.contains("-f rawvideo -pix_fmt rgba -s 1920x1080 -r 30 -i -"))
	check_true("the encoder", line.contains("-c:v h264_nvenc -preset p1"))
	check_false("no scaling at the video's size", line.contains("-vf"))
	check_true("10 s segments, numbered on", line.contains("-f segment -segment_time 10 -reset_timestamps 1 -segment_start_number 7"))
	check("into the segments folder", args[-1], "C:/rec/%06d.mp4")
	var scaled := " ".join(BHFfmpeg.record_arguments(3840, 2160, "bgra", 30, encoder, Vector2i(2000, 1124), "C:/rec", 0))
	check_true("BGRA frames", scaled.contains("-pix_fmt bgra"))
	check_true("scaled to the video's size", scaled.contains("-vf scale=2000:1124"))
	check("joined without encoding again", " ".join(BHFfmpeg.merge_arguments("C:/rec/concat.txt", "C:/out.mp4")),
			"-hide_banner -loglevel error -nostdin -y -f concat -safe 0 -i C:/rec/concat.txt -c copy C:/out.mp4")
