import { PhotoStorageService } from "../../services/PhotoStorageService";

declare global {
  var mockSupabaseClient: any;
  var mockSupabaseStorageBucket: {
    remove: jest.Mock;
  };
}

describe("PhotoStorageService", () => {
  beforeEach(() => {
    jest.clearAllMocks();
    global.mockSupabaseClient.storage.from.mockReturnValue(
      global.mockSupabaseStorageBucket,
    );
    global.mockSupabaseStorageBucket.remove.mockResolvedValue({
      data: [],
      error: null,
    });
    for (const method of ["from", "select", "eq", "order"]) {
      global.mockSupabaseClient[method].mockReturnValue(global.mockSupabaseClient);
    }
  });

  it("reads file names from signed links", () => {
    const fileNames = PhotoStorageService.getFileNames([
      {
        file_path:
          "https://example.supabase.co/storage/v1/object/sign/plant-photos/photo.jpg?token=abc",
        thumbnail_path:
          "https://example.supabase.co/storage/v1/object/sign/plant-photos/photo_thumb.jpg?token=def",
      },
    ]);

    expect(fileNames).toEqual(["photo.jpg", "photo_thumb.jpg"]);
  });

  it("collects both original and thumbnail file names", () => {
    const fileNames = PhotoStorageService.getFileNames([
      {
        file_path:
          "https://example.supabase.co/storage/v1/object/public/plant-photos/photo.jpg",
        thumbnail_path:
          "https://example.supabase.co/storage/v1/object/public/plant-photos/photo_thumb.jpg",
      },
      {
        file_path: "file:///local/photo.jpg",
      },
    ]);

    expect(fileNames).toEqual(["photo.jpg", "photo_thumb.jpg"]);
  });

  it("removes all provided files from the photo bucket", async () => {
    await PhotoStorageService.removeFiles(["photo.jpg", "photo_thumb.jpg"]);

    expect(global.mockSupabaseStorageBucket.remove).toHaveBeenCalledWith([
      "photo.jpg",
      "photo_thumb.jpg",
    ]);
  });

  it("rolls back successful uploads when a later operation fails", async () => {
    const originalError = new Error("Database insert failed");

    await expect(
      PhotoStorageService.rollbackUploads(
        ["photo.jpg", "photo_thumb.jpg"],
        originalError,
      ),
    ).rejects.toBe(originalError);

    expect(global.mockSupabaseStorageBucket.remove).toHaveBeenCalledWith([
      "photo.jpg",
      "photo_thumb.jpg",
    ]);
  });

  it("lists a household's photo files across pages", async () => {
    const url = (name: string) =>
      `https://example.supabase.co/storage/v1/object/public/plant-photos/${name}`;
    const fullPage = Array.from({ length: 1000 }, (_, i) => ({
      file_path: url(`p${i}.jpg`),
      thumbnail_path: url(`p${i}_thumb.jpg`),
    }));
    global.mockSupabaseClient.range
      .mockResolvedValueOnce({ data: fullPage, error: null })
      .mockResolvedValueOnce({
        data: [{ file_path: url("last.jpg"), thumbnail_path: null }],
        error: null,
      });

    const fileNames =
      await PhotoStorageService.getHouseholdFileNames("HAAAAAAA");

    expect(fileNames).toHaveLength(2001);
    expect(fileNames).toContain("p999_thumb.jpg");
    expect(fileNames).toContain("last.jpg");
    expect(global.mockSupabaseClient.eq).toHaveBeenCalledWith(
      "household_id",
      "HAAAAAAA",
    );
    expect(global.mockSupabaseClient.range).toHaveBeenNthCalledWith(1, 0, 999);
    expect(global.mockSupabaseClient.range).toHaveBeenNthCalledWith(
      2,
      1000,
      1999,
    );
  });

  it("fails instead of returning a partial list", async () => {
    global.mockSupabaseClient.range.mockResolvedValueOnce({
      data: null,
      error: { message: "boom" },
    });

    await expect(
      PhotoStorageService.getHouseholdFileNames("HAAAAAAA"),
    ).rejects.toThrow("Failed to list photo files: boom");
  });
});
