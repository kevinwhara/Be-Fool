using System;
using System.Collections.Generic;
using System.Drawing;
using System.Text;

namespace CBTAssistant.OCR
{
    public sealed class RecognizedTextLine
    {
        public string Text { get; private set; }
        public float Confidence { get; private set; }
        public RectangleF BoundingBox { get; private set; }

        public RecognizedTextLine(string text, float confidence, RectangleF boundingBox)
        {
            Text = text ?? string.Empty;
            Confidence = confidence;
            BoundingBox = boundingBox;
        }
    }

    public sealed class OCRResult
    {
        public List<RecognizedTextLine> Lines { get; private set; }
        public List<string> RecognizedLanguages { get; private set; }
        public double ProcessingTime { get; private set; }

        public OCRResult(List<RecognizedTextLine> lines, List<string> recognizedLanguages = null, double processingTime = 0.0)
        {
            Lines = lines ?? new List<RecognizedTextLine>();
            RecognizedLanguages = recognizedLanguages ?? new List<string> { "en-US", "id-ID" };
            ProcessingTime = processingTime;
        }

        public string FullText
        {
            get
            {
                StringBuilder sb = new StringBuilder();
                for (int i = 0; i < Lines.Count; i++)
                {
                    if (i > 0) sb.Append("\n");
                    sb.Append(Lines[i].Text);
                }
                return sb.ToString();
            }
        }

        public float AverageConfidence
        {
            get
            {
                if (Lines == null || Lines.Count == 0) return 0.0f;
                float sum = 0.0f;
                foreach (RecognizedTextLine line in Lines)
                {
                    sum += line.Confidence;
                }
                return sum / Lines.Count;
            }
        }

        public bool HasLowConfidenceWarning
        {
            get
            {
                return Lines != null && Lines.Count > 0 && AverageConfidence < 0.65f;
            }
        }
    }
}
