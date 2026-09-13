return {
  "ldelossa/gh.nvim",
  cmd = { "GH", "GHRequestedReview", "GHOpenPR", "GHReviewPR", "GHPreviewIssue", "GHOpenToPR" },
  keys = {
    {
      "<leader>Gv", "<cmd>GHRequestedReview<cr>", desc = "Github: requested reviews",
    },
  }
}
